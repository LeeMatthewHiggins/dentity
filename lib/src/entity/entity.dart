import 'dart:collection';

import 'package:dentity/dentity.dart';

typedef Entity = int;

abstract class EntityManagerListener {
  void onEntityCreated(Entity entity);
  void onEntityWillDestroy(Entity entity);
  void onEntityArchetypeChanged(
    Entity entity,
    Archetype newArchetype,
    Archetype oldArchetype,
  );
}

class EntityManager implements EntityManagerListener {
  // Weak keys keep the ownership check local to construction without
  // retaining old scenes or adding a public setter to ComponentManager.
  static final _claimedStorage = Expando<bool>();

  // IDs are allocated monotonically or reused. Direct slots avoid hashing
  // and periodic map reallocation when a scene constantly replaces entities.
  final List<Archetype?> _entityByArchetype = [];
  final Map<Archetype, Set<Entity>> _entitiesByArchetype = {};

  int _live = 0;
  ComponentManager get componentManager => _componentManager;
  final ComponentManager _componentManager;
  final ArchetypeManagerInterface _archetypeManager;
  final Map<Archetype, Queue<Entity>> _recycleBin = {};
  final Set<Queue<Entity>> _nonEmptyBins = {};
  List<EntityManagerListener> _observers = const [];
  final Set<Entity> _deletionQueue = {};
  final Map<Entity, (Archetype, List<Component>)> _creationQueue = {};
  final List<void Function()> _edits = [];
  bool _runningSystem = false;
  bool _flushing = false;
  EntityStats? _entityStats;
  ArchetypeStats? _archetypeStats;
  final Map<Archetype, EntityView> _viewCache = {};

  /// Number of live entities. Pending creations are excluded.
  int get entityCount => _live;

  Iterable<Entity> get entities => _entitiesByArchetype.values.expand((e) => e);

  /// Owns the storage exclusively because each manager allocates its own IDs.
  EntityManager(this._componentManager)
      : _archetypeManager = _componentManager.archetypeManager {
    if (_claimedStorage[_componentManager] == true) {
      throw StateError(
          'Create a fresh ComponentManager for each EntityManager');
    }
    _claimedStorage[_componentManager] = true;
  }

  void setStats(EntityStats? entityStats, ArchetypeStats? archetypeStats) {
    _entityStats = entityStats;
    _archetypeStats = archetypeStats;
    entityStats?.syncGauges(
        entityCount, _creationQueue.length, _deletionQueue.length);
  }

  void updateArchetypeStats() {
    if (_archetypeStats == null) return;
    for (final entry in _entitiesByArchetype.entries) {
      _archetypeStats!.updateEntityCount(entry.key, entry.value.length);
    }
    for (final entry in _recycleBin.entries) {
      _archetypeStats!.updateRecycleBinSize(entry.key, entry.value.length);
    }
  }

  /// Keep iterators valid for the entire system, including custom systems.
  /// Components may be mutated in place. Structural edits are committed in
  /// order before the next system starts.
  void runSystem(System system, Duration delta) {
    if (_runningSystem || _flushing) {
      throw StateError('Cannot run a system during an update');
    }
    _runningSystem = true;
    try {
      system.process(delta);
      _runningSystem = false;
      _flushing = true;
      for (final edit in _edits) {
        edit();
      }
    } finally {
      _runningSystem = false;
      _flushing = false;
      _edits.clear();
    }
  }

  /// Snapshot the iterable once. The component instances are retained.
  Entity createEntity(Iterable<Component> components) {
    final list = List<Component>.of(components, growable: false);
    final archetype = _archetypeManager.getArchetype(
      list.map((c) => c.runtimeType),
    );
    final preferred = _recycleBin[archetype];
    final (bin, entity) = preferred != null && preferred.isNotEmpty
        ? (preferred, preferred.first)
        : _findFreeSlot(list);
    _componentManager.validateComponents(entity, list);
    if (bin != null) {
      if (entity == bin.first) {
        bin.removeFirst();
      } else {
        bin.remove(entity);
      }
      if (bin.isEmpty) _nonEmptyBins.remove(bin);
      _entityStats?.incrementRecycled();
    } else {
      _entityByArchetype.add(null);
    }
    _creationQueue[entity] = (archetype, list);
    _entityStats?.updateCreationQueueSize(_creationQueue.length);
    return entity;
  }

  /// Requests from listeners are left for the next drain.
  void processCreationQueue() {
    if (_runningSystem || _flushing || _creationQueue.isEmpty) return;
    _flushing = true;
    try {
      for (final entity in _creationQueue.keys.toList(growable: false)) {
        final (archetype, components) = _creationQueue[entity]!;
        _componentManager.addComponents(entity, components);
        _creationQueue.remove(entity);
        _updateEntityArchetype(entity, archetype);
        _entityStats?.incrementCreated();
        onEntityCreated(entity);
      }
    } finally {
      _flushing = false;
      _entityStats?.updateCreationQueueSize(_creationQueue.length);
    }
  }

  /// Clone the source now, including when it is waiting in the creation queue.
  Entity cloneEntity(Entity entity) {
    _requireEntity(entity);
    final components =
        _creationQueue[entity]?.$2 ?? _componentManager.getComponents(entity);
    return createEntity(components.map((c) => c.clone()));
  }

  @pragma('vm:prefer-inline')
  bool hasEntity(Entity entity) => getArchetype(entity) != null;

  void _requireEntity(Entity entity) {
    if (!hasEntity(entity) && !_creationQueue.containsKey(entity)) {
      throw ArgumentError.value(entity, 'entity', 'Unknown entity');
    }
  }

  void destroyEntity(Entity entity) {
    if (!hasEntity(entity) && !_creationQueue.containsKey(entity)) return;
    _deletionQueue.add(entity);
    _entityStats?.updateDeletionQueueSize(_deletionQueue.length);
  }

  void processDeletionQueue() {
    if (_runningSystem || _flushing || _deletionQueue.isEmpty) return;
    _flushing = true;
    try {
      for (final entity in _deletionQueue.toList(growable: false)) {
        final pending = _creationQueue.remove(entity);
        if (pending != null) {
          // Created and destroyed inside a system before its first drain.
          _recycle(entity, pending.$1);
        } else {
          onEntityWillDestroy(entity);
          final archetype = _entityByArchetype[entity]!;
          _componentManager.removeAllComponents(entity);
          _entitiesByArchetype[archetype]!.remove(entity);
          _entityByArchetype[entity] = null;
          _live--;
          _recycle(entity, archetype);
          _entityStats?.incrementDestroyed();
        }
        _deletionQueue.remove(entity);
      }
    } finally {
      _flushing = false;
      _entityStats?.updateCreationQueueSize(_creationQueue.length);
      _entityStats?.updateDeletionQueueSize(_deletionQueue.length);
    }
  }

  // An entity can die with a different set of components than it started
  // with. Reuse a compatible free ID before growing the world's storage.
  (Queue<Entity>?, Entity) _findFreeSlot(List<Component> components) {
    final next = _entityByArchetype.length;
    if (_nonEmptyBins.isEmpty) return (null, next);
    var limit = next;
    for (final component in components) {
      final column = _componentManager.getComponentArray(component.runtimeType);
      if (column is ContiguousSparseList<Component> &&
          column.isFixedLength &&
          column.capacity < limit) {
        limit = column.capacity;
      }
    }
    for (final bin in _nonEmptyBins) {
      for (final id in bin) {
        if (id < limit) return (bin, id);
      }
    }
    // Validation will report the full fixed column without consuming an ID.
    return (null, next);
  }

  void _recycle(Entity entity, Archetype archetype) {
    final bin = _recycleBin.putIfAbsent(archetype, Queue<Entity>.new);
    if (bin.isEmpty) _nonEmptyBins.add(bin);
    bin.addLast(entity);
  }

  /// Add or replace components while preserving all unrelated types.
  void addComponents(Entity entity, Iterable<Component> components) {
    _requireEntity(entity);
    final list = List<Component>.of(components, growable: false);
    if (list.isEmpty) return;
    _componentManager.validateComponents(entity, list);
    final types = list.map((c) => c.runtimeType);
    final added = _archetypeManager.getArchetype(types);
    final pending = _creationQueue[entity];
    if (pending != null) {
      final merged = {
        for (final c in pending.$2) c.runtimeType: c,
        for (final c in list) c.runtimeType: c,
      };
      _creationQueue[entity] = (
        _archetypeManager.getArchetype(merged.keys),
        merged.values.toList(growable: false),
      );
      return;
    }
    void apply() {
      final current = _entityByArchetype[entity]!;
      final next = _archetypeManager is ArchetypeManagerBigInt
          ? (current as BigInt) | (added as BigInt)
          : _archetypeManager.getArchetype({
              ..._archetypeManager.getComponentTypes(current),
              ...types,
            });
      _componentManager.addComponents(entity, list);
      _updateEntityArchetype(entity, next);
    }

    if (_runningSystem) {
      _edits.add(apply);
    } else {
      apply();
    }
  }

  void removeComponents(Entity entity, Iterable<Type> componentTypes) {
    _requireEntity(entity);
    final types = componentTypes.toSet();
    if (types.isEmpty) return;
    final removed = _archetypeManager.getArchetype(types);
    final pending = _creationQueue[entity];
    if (pending != null) {
      final remaining = pending.$2
          .where((c) => !types.contains(c.runtimeType))
          .toList(growable: false);
      _creationQueue[entity] = (
        _archetypeManager.getArchetype(remaining.map((c) => c.runtimeType)),
        remaining,
      );
      return;
    }
    void apply() {
      final current = _entityByArchetype[entity]!;
      final next = _archetypeManager is ArchetypeManagerBigInt
          ? (current as BigInt) & ~(removed as BigInt)
          : _archetypeManager.getArchetype(_archetypeManager
              .getComponentTypes(current)
              .where((type) => !types.contains(type)));
      _componentManager.removeComponentsByType(entity, types);
      _updateEntityArchetype(entity, next);
    }

    if (_runningSystem) {
      _edits.add(apply);
    } else {
      apply();
    }
  }

  @pragma('vm:prefer-inline')
  Archetype? getArchetype(Entity entity) =>
      entity >= 0 && entity < _entityByArchetype.length
          ? _entityByArchetype[entity]
          : null;

  Iterable<Entity> getEntitiesWithComponents(Set<Type> types) {
    final archetype = _archetypeManager.getArchetype(types);
    return getEntitiesMatching(archetype);
  }

  Iterable<Entity> getEntitiesMatching(Archetype archetype) =>
      _MatchingEntities(this, archetype);

  EntityView getOrCreateView(Archetype archetype) {
    return _viewCache.putIfAbsent(
      archetype,
      () => EntityView(this, archetype),
    );
  }

  void clearViewCache() {
    _viewCache.clear();
  }

  int get viewCacheSize => _viewCache.length;

  void _updateEntityArchetype(Entity entity, Archetype newArchetype) {
    final previousArchetype = getArchetype(entity);
    if (previousArchetype == newArchetype) return;
    _entityByArchetype[entity] = newArchetype;
    _entitiesByArchetype.putIfAbsent(newArchetype, () => {}).add(entity);
    if (previousArchetype == null) {
      _live++;
    } else {
      _entitiesByArchetype[previousArchetype]!.remove(entity);
      onEntityArchetypeChanged(entity, newArchetype, previousArchetype);
    }
  }

  // Copy on subscription changes, not on each notification. Listeners can
  // subscribe or unsubscribe while a callback is running.
  void addObserver(EntityManagerListener observer) {
    _observers = [..._observers, observer];
  }

  void removeObserver(EntityManagerListener observer) {
    _observers = [..._observers]..remove(observer);
  }

  @override
  void onEntityCreated(Entity entity) {
    for (var observer in _observers) {
      observer.onEntityCreated(entity);
    }
  }

  @override
  void onEntityWillDestroy(Entity entity) {
    for (var observer in _observers) {
      observer.onEntityWillDestroy(entity);
    }
  }

  @override
  void onEntityArchetypeChanged(
    Entity entity,
    Archetype newArchetype,
    Archetype oldArchetype,
  ) {
    for (var observer in _observers) {
      observer.onEntityArchetypeChanged(entity, newArchetype, oldArchetype);
    }
  }
}

/// Bucket sets keep their identity even when empty. A view needs a new
/// matching list only when an entirely new archetype first appears.
class _MatchingEntities extends Iterable<Entity> {
  _MatchingEntities(this.manager, this.filter);

  final EntityManager manager;
  final Archetype filter;
  int _bucketCount = -1;
  final _matches = <Set<Entity>>[];

  List<Set<Entity>> get _buckets {
    final buckets = manager._entitiesByArchetype;
    if (_bucketCount != buckets.length) {
      _matches.clear();
      for (final entry in buckets.entries) {
        if (manager._archetypeManager.isSubtype(entry.key, filter)) {
          _matches.add(entry.value);
        }
      }
      _bucketCount = buckets.length;
    }
    return _matches;
  }

  @override
  Iterator<Entity> get iterator {
    final buckets = _buckets;
    if (buckets.length == 1) return buckets.first.iterator;
    return buckets.expand((bucket) => bucket).iterator;
  }

  @override
  int get length {
    var count = 0;
    for (final bucket in _buckets) {
      count += bucket.length;
    }
    return count;
  }
}
