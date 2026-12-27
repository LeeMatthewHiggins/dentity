part of '../world/world.dart';

/// A reusable slot in one world. Use [EntityRef] across asynchronous gaps.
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
  final List<_Bucket?> _bucketById = [];
  final Map<Archetype, _Bucket> _entitiesByArchetype = {};

  // Bucket identities and creation order are stable, even when emptied.
  final List<_Bucket> _buckets = [];

  // One pair of links per slot, shared across all archetypes. Every live
  // entity belongs to exactly one bucket, and IDs can move between buckets.
  final _next = <int>[];
  final _previous = <int>[];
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
  bool _writingColumns = false;
  late final bool _defaultStorage =
      _componentManager.runtimeType == ComponentManager;
  bool _failed = false;

  /// True after an exception escapes a system or structural commit.
  bool get hasFailed => _failed;

  /// True while the manager has queued structural work.
  bool get hasPendingChanges =>
      _creationQueue.isNotEmpty ||
      _deletionQueue.isNotEmpty ||
      _edits.isNotEmpty;

  void _checkHealthy() {
    if (_writingColumns) {
      throw StateError(
          'Cannot issue commands from a component storage callback');
    }
    if (_failed) throw StateError('Update failed. Create a fresh World.');
  }

  // Identity is the generation. Only tracked slots allocate a token, and
  // recycling clears the slot before its ID can be allocated again.
  List<EntityRef?>? _refs;

  EntityRef _ref(Entity id) {
    _requireEntity(id);
    final refs = _refs ??= [];
    if (id >= refs.length) refs.length = _bucketById.length;
    return refs[id] ??= EntityRef._(id);
  }

  @pragma('vm:prefer-inline')
  bool _owns(EntityRef ref) {
    final refs = _refs;
    return refs != null &&
        ref._slot < refs.length &&
        identical(refs[ref._slot], ref);
  }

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
  void runSystem(System system, Duration delta) =>
      _runEdits(() => system.process(delta));

  void _runEdits(void Function() changes) {
    _checkHealthy();
    if (_runningSystem || _flushing) {
      throw StateError('Cannot run a system during an update');
    }
    _runningSystem = true;
    try {
      changes();
      _runningSystem = false;
      _flushing = true;
      for (final edit in _edits) {
        edit();
      }
    } catch (_) {
      _failed = true;
      rethrow;
    } finally {
      _runningSystem = false;
      _flushing = false;
      _edits.clear();
    }
  }

  // Spawning a batch of the same prefab only needs one BigInt mask.
  List<Type> _lastTypes = const [];
  Archetype? _lastMask;

  Archetype _spawnMask(List<Component> components) {
    final mask = _lastMask;
    if (mask != null && components.length == _lastTypes.length) {
      var i = 0;
      while (
          i < components.length && components[i].runtimeType == _lastTypes[i]) {
        i++;
      }
      if (i == components.length) return mask;
    }
    final types = [for (final component in components) component.runtimeType];
    final next = _archetypeManager.getArchetype(types);
    _lastTypes = types;
    return _lastMask = next;
  }

  /// Snapshot the iterable once. The component instances are retained.
  Entity createEntity(Iterable<Component> components) {
    _checkHealthy();
    final list = List<Component>.of(components, growable: false);
    final archetype = _spawnMask(list);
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
      _bucketById.add(null);
      _next.add(-1);
      _previous.add(-1);
    }
    _creationQueue[entity] = (archetype, list);
    _entityStats?.updateCreationQueueSize(_creationQueue.length);
    return entity;
  }

  // Re-entering while a column and its bucket disagree could unlink an ID
  // twice. Entity listeners run only after these short critical sections.
  @pragma('vm:prefer-inline')
  void _mutateColumns(void Function() apply) {
    _writingColumns = true;
    try {
      apply();
    } finally {
      _writingColumns = false;
    }
  }

  void _write(Entity id, List<Component> batch) => _mutateColumns(() {
        if (_defaultStorage) {
          _componentManager._writeComponents(id, batch);
        } else {
          _componentManager.addComponents(id, batch);
        }
      });

  void _remove(Entity id, Iterable<Type> types) => _mutateColumns(() {
        if (_defaultStorage) {
          _componentManager._removeValidated(id, types);
        } else {
          _componentManager.removeComponentsByType(id, types);
        }
      });

  void _clear(Entity id, _Bucket bucket) => _mutateColumns(() {
        if (_defaultStorage) {
          _componentManager._clearColumns(id, bucket._columns);
        } else {
          _componentManager.removeAllComponents(id);
        }
      });

  /// Requests from listeners are left for the next drain.
  void processCreationQueue() {
    _checkHealthy();
    if (_runningSystem || _flushing || _creationQueue.isEmpty) return;
    _flushing = true;
    try {
      for (final entity in _creationQueue.keys.toList(growable: false)) {
        final (archetype, components) = _creationQueue[entity]!;
        _write(entity, components);
        _creationQueue.remove(entity);
        _updateEntityArchetype(entity, archetype);
        _entityStats?.incrementCreated();
        onEntityCreated(entity);
      }
    } catch (_) {
      _failed = true;
      rethrow;
    } finally {
      _flushing = false;
      _entityStats?.updateCreationQueueSize(_creationQueue.length);
    }
  }

  /// Clone the source now, including when it is waiting in the creation queue.
  Entity cloneEntity(Entity entity) {
    _checkHealthy();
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
    _checkHealthy();
    if (!hasEntity(entity) && !_creationQueue.containsKey(entity)) return;
    _deletionQueue.add(entity);
    _entityStats?.updateDeletionQueueSize(_deletionQueue.length);
  }

  void processDeletionQueue() {
    _checkHealthy();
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
          final bucket = _bucketById[entity]!;
          final archetype = bucket.mask;
          _clear(entity, bucket);
          bucket.remove(entity);
          _bucketById[entity] = null;
          _live--;
          _recycle(entity, archetype);
          _entityStats?.incrementDestroyed();
        }
        _deletionQueue.remove(entity);
      }
    } catch (_) {
      _failed = true;
      rethrow;
    } finally {
      _flushing = false;
      _entityStats?.updateCreationQueueSize(_creationQueue.length);
      _entityStats?.updateDeletionQueueSize(_deletionQueue.length);
    }
  }

  // An entity can die with a different set of components than it started
  // with. Reuse a compatible free ID before growing the world's storage.
  (Queue<Entity>?, Entity) _findFreeSlot(List<Component> components) {
    final next = _bucketById.length;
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
    final refs = _refs;
    if (refs != null && entity < refs.length) refs[entity] = null;
    final bin = _recycleBin.putIfAbsent(archetype, Queue<Entity>.new);
    if (bin.isEmpty) _nonEmptyBins.add(bin);
    bin.addLast(entity);
  }

  void _scheduleEdit(void Function() edit) {
    if (_runningSystem) {
      _edits.add(edit);
      return;
    }
    try {
      edit();
    } catch (_) {
      _failed = true;
      rethrow;
    }
  }

  /// Add or replace components while preserving all unrelated types.
  void addComponents(Entity entity, Iterable<Component> components) {
    _checkHealthy();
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
      final current = _bucketById[entity]!.mask;
      final next = _archetypeManager is ArchetypeManagerBigInt
          ? (current as BigInt) | (added as BigInt)
          : _archetypeManager.getArchetype({
              ..._archetypeManager.getComponentTypes(current),
              ...types,
            });
      _write(entity, list);
      _updateEntityArchetype(entity, next);
    }

    _scheduleEdit(apply);
  }

  void removeComponents(Entity entity, Iterable<Type> componentTypes) {
    _checkHealthy();
    _requireEntity(entity);
    final types = componentTypes is List<Type> && componentTypes.length == 1
        ? [componentTypes.first]
        : componentTypes.toSet();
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
      final current = _bucketById[entity]!.mask;
      final next = _archetypeManager is ArchetypeManagerBigInt
          ? (current as BigInt) & ~(removed as BigInt)
          : _archetypeManager.getArchetype(_archetypeManager
              .getComponentTypes(current)
              .where((type) => !types.contains(type)));
      _remove(entity, types);
      _updateEntityArchetype(entity, next);
    }

    _scheduleEdit(apply);
  }

  @pragma('vm:prefer-inline')
  Archetype? getArchetype(Entity entity) =>
      entity >= 0 && entity < _bucketById.length
          ? _bucketById[entity]?.mask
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
    final previous = _bucketById[entity];
    if (previous?.mask == newArchetype) return;
    final bucket = _entitiesByArchetype.putIfAbsent(newArchetype, () {
      final ids = _Bucket(this, newArchetype);
      _buckets.add(ids);
      return ids;
    });
    previous?.remove(entity);
    _bucketById[entity] = bucket;
    bucket.add(entity);
    if (previous == null) {
      _live++;
    } else {
      onEntityArchetypeChanged(entity, newArchetype, previous.mask);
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

/// IDs in order of arrival. Deleting a slot never moves another entity.
final class _Bucket extends Iterable<Entity> {
  _Bucket(this.owner, this.mask);
  final Archetype mask;
  late final _columns = owner.componentManager._columnsFor(mask);
  final EntityManager owner;
  int _first = -1;
  int _last = -1;
  int _size = 0;
  int _revision = 0;

  @override
  int get length => _size;

  @override
  bool get isEmpty => _size == 0;

  void add(Entity id) {
    if (_last < 0) {
      _first = id;
    } else {
      owner._next[_last] = id;
    }
    owner._previous[id] = _last;
    owner._next[id] = -1;
    _last = id;
    _size++;
    _revision++;
  }

  void remove(Entity id) {
    final prev = owner._previous[id];
    final next = owner._next[id];
    if (prev < 0) {
      _first = next;
    } else {
      owner._next[prev] = next;
    }
    if (next < 0) {
      _last = prev;
    } else {
      owner._previous[next] = prev;
    }
    _size--;
    _revision++;
  }

  @override
  Iterator<Entity> get iterator => _BucketIterator(this);
}

final class _BucketIterator implements Iterator<Entity> {
  _BucketIterator(this._bucket) : _revision = _bucket._revision;
  final _Bucket _bucket;
  final int _revision;
  @override
  int current = -2;

  @override
  @pragma('vm:prefer-inline')
  bool moveNext() {
    if (current == -1) return false;
    if (_revision != _bucket._revision) {
      throw ConcurrentModificationError(_bucket);
    }
    current = current == -2 ? _bucket._first : _bucket.owner._next[current];
    return current >= 0;
  }
}

/// Buckets keep their identity even when empty. A view needs a new
/// matching list only when an entirely new archetype first appears.
class _MatchingEntities extends Iterable<Entity> {
  _MatchingEntities(this.manager, this.filter);

  final EntityManager manager;
  final Archetype filter;
  int _bucketCount = 0;
  final _matches = <_Bucket>[];

  List<_Bucket> get _buckets {
    final buckets = manager._buckets;
    while (_bucketCount < buckets.length) {
      final ids = buckets[_bucketCount++];
      if (manager._archetypeManager.isSubtype(ids.mask, filter)) {
        _matches.add(ids);
      }
    }
    return _matches;
  }

  @override
  Iterator<Entity> get iterator {
    final buckets = _buckets;
    if (buckets.length == 1) return buckets.first.iterator;
    return _ViewIterator(buckets);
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

// Buckets are append-only. Capture their count so a second traversal that
// discovers more archetypes cannot restart an already exhausted iterator.
final class _ViewIterator implements Iterator<Entity> {
  _ViewIterator(this._buckets) : _end = _buckets.length;

  final List<_Bucket> _buckets;
  final int _end;
  int _index = 0;
  _BucketIterator? _rows;

  @override
  int get current => _rows!.current;

  @override
  bool moveNext() {
    if (_rows?.moveNext() ?? false) return true;
    while (_index < _end) {
      final bucket = _buckets[_index++];
      if (bucket.isEmpty) continue;
      _rows = _BucketIterator(bucket);
      return _rows!.moveNext();
    }
    _rows = null;
    return false;
  }
}
