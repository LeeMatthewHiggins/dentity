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

// Record type checks made pending table writes expensive in AOT builds.
final class _Spawn {
  _Spawn(this.components, [this._layout]);
  final List<Component> components;
  _SpawnLayout? _layout;
  _SpawnLayout get layout => _layout!;
}

// Preserve duplicate types and input order when reusing a row binding.
final class _SpawnLayout {
  _SpawnLayout(this.mask, this.types, this.columns);
  final Archetype mask;
  final List<Type> types;
  final List<SparseList<Component>>? columns;

  // Contiguous columns never shrink, so a smaller recycled ID still fits.
  int validatedThrough = -1;

  bool matches(List<Component> row) {
    if (row.length != types.length) return false;
    for (var i = 0; i < types.length; i++) {
      if (row[i].runtimeType != types[i]) return false;
    }
    return true;
  }
}

class EntityManager implements EntityManagerListener {
  // Weak keys enforce exclusive ownership without retaining old scenes.
  static final _claimedStorage = Expando<bool>();

  final List<_Bucket?> _bucketById = [];
  final Map<Archetype, _Bucket> _entitiesByArchetype = {};

  // Bucket identities and creation order are stable, even when emptied.
  final List<_Bucket> _buckets = [];

  // All buckets share one pair of links per slot because membership is exclusive.
  var _next = Int32List(0);
  var _previous = Int32List(0);
  int _live = 0;
  ComponentManager get componentManager => _componentManager;
  final ComponentManager _componentManager;
  final ArchetypeManagerInterface _archetypeManager;
  final Map<Archetype, Queue<Entity>> _recycleBin = {};
  final Set<Queue<Entity>> _nonEmptyBins = {};
  Archetype? _lastFreedMask;
  Queue<Entity>? _lastBin;
  _Bucket? _lastBucket;

  List<EntityManagerListener> _observers = const [];
  // Deduplicate even a repeated request from onEntityWillDestroy.
  final _deletionQueue = Queue<Entity>();
  var _deleting = Uint8List(0);
  // A pending ID has no bucket. Reuse its links for constant-time cancellation.
  late final _creationQueue = _Bucket(this, Object());
  List<_BatchSlot?>? _batchSlots;
  final _pending = <_Spawn?>[];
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

  // Token identity is the generation. Clear it before reusing the slot.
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
  final _filteredViews = <(Archetype, Archetype), EntityView>{};
  Int32List? _denseOffsets;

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

  _SpawnLayout? _lastLayout;

  _SpawnLayout _layoutFor(List<Component> components) {
    final last = _lastLayout;
    if (last != null && last.matches(components)) return last;
    final types = [for (final component in components) component.runtimeType];
    final mask = _archetypeManager.getArchetype(types);
    final columns = _defaultStorage &&
            _archetypeManager.runtimeType == ArchetypeManagerBigInt
        ? [for (final type in types) _componentManager._componentArrays[type]!]
        : null;
    return _lastLayout = _SpawnLayout(mask, types, columns);
  }

  /// Snapshot the iterable once. The component instances are retained.
  Entity createEntity(Iterable<Component> components) {
    _checkHealthy();
    final list = List<Component>.of(components, growable: false);
    _checkHealthy();
    return _reserve(_Spawn(list));
  }

  // A custom capacity check can reenter before this ID is reserved.
  Entity _reserve(_Spawn spawn) {
    _writingColumns = true;
    try {
      spawn._layout ??= _layoutFor(spawn.components);
      final id = _allocate(spawn);
      _pending[id] = spawn;
      _creationQueue.add(id);
      _entityStats?.updateCreationQueueSize(_creationQueue.length);
      return id;
    } finally {
      _writingColumns = false;
    }
  }

  Entity _allocate(_Spawn spawn) {
    final layout = spawn.layout;
    final archetype = layout.mask;
    final preferred = identical(_lastFreedMask, archetype)
        ? _lastBin
        : _recycleBin[archetype];
    final Queue<Entity>? bin;
    final Entity entity;
    if (preferred != null && preferred.isNotEmpty) {
      bin = preferred;
      entity = preferred.first;
    } else {
      (bin, entity) = _findFreeSlot(spawn.components);
    }
    if (!_defaultStorage || entity > layout.validatedThrough) {
      _componentManager.validateComponents(entity, spawn.components);
      layout.validatedThrough = entity;
    }
    if (bin != null) {
      if (entity == bin.first) {
        bin.removeFirst();
      } else {
        bin.remove(entity);
      }
      if (bin.isEmpty) _nonEmptyBins.remove(bin);
      _entityStats?.incrementRecycled();
    } else {
      _appendSlot(entity);
    }
    return entity;
  }

  // A missing link is -1. All three tables grow together.
  void _appendSlot(Entity id) {
    if (id == _next.length) {
      if (id > 0x7fffffff) throw StateError('Entity index exceeds 32 bits');
      final capacity = id == 0 ? 64 : id * 2;
      _next = Int32List(capacity)..setAll(0, _next);
      _previous = Int32List(capacity)..setAll(0, _previous);
      _deleting = Uint8List(capacity)..setAll(0, _deleting);
    }
    _bucketById.add(null);
    _pending.add(null);
  }

  // Reentry while a column and its bucket disagree could unlink an ID twice.
  // Pass values directly to avoid allocating a closure for each write.
  void _mutateColumns(Entity id,
      {List<Component>? add, Iterable<Type>? remove, _Bucket? clear}) {
    _writingColumns = true;
    try {
      if (add != null) {
        _write(id, add);
      } else if (remove != null) {
        _remove(id, remove);
      } else if (_defaultStorage) {
        _componentManager._clearOccupied(id, clear!._columns);
      } else {
        _componentManager.removeAllComponents(id);
      }
    } finally {
      _writingColumns = false;
    }
  }

  void _write(Entity id, List<Component> batch) {
    if (_defaultStorage) {
      _componentManager._writeDirect(id, batch);
    } else {
      _componentManager.addComponents(id, batch);
    }
  }

  void _remove(Entity id, Iterable<Type> types) {
    if (_defaultStorage) {
      _componentManager._removeValidated(id, types);
    } else {
      _componentManager.removeComponentsByType(id, types);
    }
  }

  /// Requests from listeners are left for the next drain.
  void processCreationQueue() {
    _checkHealthy();
    if (_runningSystem || _flushing || _creationQueue.isEmpty) return;
    _flushing = true;
    try {
      _commitCreations(_creationQueue.length);
    } catch (_) {
      _failed = true;
      rethrow;
    } finally {
      _flushing = false;
      _entityStats?.updateCreationQueueSize(_creationQueue.length);
    }
  }

  void _writeSpawn(Entity id, _Spawn spawn) {
    final columns = spawn.layout.columns;
    if (columns == null || _componentManager._observers.isNotEmpty) {
      return _mutateColumns(id, add: spawn.components);
    }
    _writingColumns = true;
    try {
      for (var i = 0; i < columns.length; i++) {
        columns[i][id] = spawn.components[i];
      }
    } finally {
      _writingColumns = false;
    }
  }

  // Snapshot the count only. Listeners can edit later spawns or append requests.
  void _commitCreations(int count) {
    for (var i = 0; i < count; i++) {
      final entity = _creationQueue._first;
      final spawn = _pending[entity]!;
      _writeSpawn(entity, spawn);
      _creationQueue.remove(entity);
      _pending[entity] = null;
      _updateEntityArchetype(entity, spawn.layout.mask);
      _entityStats?.incrementCreated();
      onEntityCreated(entity);
    }
  }

  /// Clone the source now, including when it is waiting in the creation queue.
  Entity cloneEntity(Entity entity) {
    _checkHealthy();
    _requireEntity(entity);
    final components =
        _pending[entity]?.components ?? _componentManager.getComponents(entity);
    return createEntity(components.map((c) => c.clone()));
  }

  @pragma('vm:prefer-inline')
  bool hasEntity(Entity entity) => getArchetype(entity) != null;

  bool _isPending(Entity id) =>
      id >= 0 && id < _pending.length && _pending[id] != null;

  void _requireEntity(Entity entity) {
    if (!hasEntity(entity) && !_isPending(entity)) {
      throw ArgumentError.value(entity, 'entity', 'Unknown entity');
    }
  }

  void destroyEntity(Entity entity) {
    _checkHealthy();
    if (!hasEntity(entity) && !_isPending(entity)) return;
    if (_deleting[entity] != 0) return;
    _deleting[entity] = 1;
    _deletionQueue.addLast(entity);
    _entityStats?.updateDeletionQueueSize(_deletionQueue.length);
  }

  void processDeletionQueue() {
    _checkHealthy();
    if (_runningSystem || _flushing || _deletionQueue.isEmpty) return;
    _flushing = true;
    try {
      final count = _deletionQueue.length;
      for (var i = 0; i < count; i++) {
        final entity = _deletionQueue.first;
        final pending = _pending[entity];
        if (pending != null) {
          _creationQueue.remove(entity);
          _pending[entity] = null;
          _recycle(entity, pending.layout.mask);
        } else {
          onEntityWillDestroy(entity);
          final bucket = _bucketById[entity]!;
          final archetype = bucket.mask;
          _mutateColumns(entity, clear: bucket);
          bucket.remove(entity);
          _bucketById[entity] = null;
          _live--;
          _recycle(entity, archetype);
          _entityStats?.incrementDestroyed();
        }
        _deletionQueue.removeFirst();
        _deleting[entity] = 0;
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

  // Membership can change before deletion. Try another free ID before growing.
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
    final slots = _batchSlots;
    if (slots != null && entity < slots.length) {
      slots[entity]?.id = null;
      slots[entity] = null;
    }
    final refs = _refs;
    if (refs != null && entity < refs.length) refs[entity] = null;
    final bin = identical(_lastFreedMask, archetype)
        ? _lastBin!
        : _recycleBin.putIfAbsent(archetype, Queue<Entity>.new);
    _lastBin = bin;
    _lastFreedMask = archetype;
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

  // A pending edit replaces only this spawn, never its batch template.
  void _replacePending(Entity id, Iterable<Component> components) {
    final values = components.toList(growable: false);
    _pending[id] = _Spawn(values, _layoutFor(values));
  }

  /// Add or replace components while preserving all unrelated types.
  void addComponents(Entity entity, Iterable<Component> components) {
    _checkHealthy();
    final list = List<Component>.of(components, growable: false);
    // Consuming a lazy input can itself drain pending deletions.
    _checkHealthy();
    _requireEntity(entity);
    if (list.isEmpty) return;
    _writingColumns = true;
    try {
      _componentManager.validateComponents(entity, list);
    } finally {
      _writingColumns = false;
    }
    final types = list.map((c) => c.runtimeType);
    final added = _archetypeManager.getArchetype(types);
    final pending = _pending[entity];
    if (pending != null) {
      final merged = {
        for (final c in pending.components) c.runtimeType: c,
        for (final c in list) c.runtimeType: c,
      };
      _replacePending(entity, merged.values);
      return;
    }
    void apply() {
      final bucket = _bucketById[entity]!;
      final current = bucket.mask;
      final next = _archetypeManager is ArchetypeManagerBigInt
          ? bucket.withAdded(added as BigInt)
          : _archetypeManager.getArchetype({
              ..._archetypeManager.getComponentTypes(current),
              ...types,
            });
      _mutateColumns(entity, add: list);
      _updateEntityArchetype(entity, next);
    }

    _scheduleEdit(apply);
  }

  void removeComponents(Entity entity, Iterable<Type> componentTypes) {
    _checkHealthy();
    final types = componentTypes is List<Type> && componentTypes.length == 1
        ? [componentTypes.first]
        : componentTypes.toSet();
    _checkHealthy();
    _requireEntity(entity);
    if (types.isEmpty) return;
    final removed = _archetypeManager.getArchetype(types);
    final pending = _pending[entity];
    if (pending != null) {
      _replacePending(entity,
          pending.components.where((c) => !types.contains(c.runtimeType)));
      return;
    }
    void apply() {
      final bucket = _bucketById[entity]!;
      final current = bucket.mask;
      final next = _archetypeManager is ArchetypeManagerBigInt
          ? bucket.without(removed as BigInt)
          : _archetypeManager.getArchetype(_archetypeManager
              .getComponentTypes(current)
              .where((type) => !types.contains(type)));
      _mutateColumns(entity, remove: types);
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
    _filteredViews.clear();
  }

  int get viewCacheSize => _viewCache.length + _filteredViews.length;

  _Bucket _newBucket(Archetype mask) {
    final bucket = _Bucket(this, mask);
    _buckets.add(bucket);
    return _entitiesByArchetype[mask] = bucket;
  }

  void _updateEntityArchetype(Entity entity, Archetype newArchetype) {
    final previous = _bucketById[entity];
    if (previous?.mask == newArchetype) {
      previous?._dense?.refresh(entity);
      return;
    }
    final last = _lastBucket;
    final bucket = last != null && identical(last.mask, newArchetype)
        ? last
        : _entitiesByArchetype[newArchetype] ?? _newBucket(newArchetype);
    _lastBucket = bucket;
    previous?.remove(entity);
    _bucketById[entity] = bucket;
    bucket.add(entity);
    if (previous == null) {
      _live++;
    } else {
      onEntityArchetypeChanged(entity, newArchetype, previous.mask);
    }
  }

  // Listeners can unsubscribe mid-callback. Copy only on subscription changes.
  void addObserver(EntityManagerListener observer) {
    _observers = [..._observers, observer];
  }

  void removeObserver(EntityManagerListener observer) {
    _observers = [..._observers]..remove(observer);
  }

  @override
  void onEntityCreated(Entity entity) {
    if (_observers.isEmpty) return;
    for (var observer in _observers) {
      observer.onEntityCreated(entity);
    }
  }

  @override
  void onEntityWillDestroy(Entity entity) {
    if (_observers.isEmpty) return;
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
    if (_observers.isEmpty) return;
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
  _DenseRows? _dense;

  // Cache one transition each way for repeated tag toggles.
  BigInt? _added, _removed, _union, _difference;

  BigInt withAdded(BigInt added) {
    if (identical(added, _added)) return _union!;
    _added = added;
    return _union = (mask as BigInt) | added;
  }

  BigInt without(BigInt removed) {
    if (identical(removed, _removed)) return _difference!;
    _removed = removed;
    return _difference = (mask as BigInt) & ~removed;
  }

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
    _dense?.add(id);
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
    _dense?.remove(id);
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
  _MatchingEntities(this.manager, this.filter, [this.rejected = const []]);

  bool get canGroup =>
      manager.runtimeType == EntityManager && manager._defaultStorage;

  final List<Archetype> rejected;
  bool matches(Archetype mask) {
    final masks = manager._archetypeManager;
    if (!masks.isSubtype(mask, filter)) return false;
    for (final type in rejected) {
      if (masks.isSubtype(mask, type)) return false;
    }
    return true;
  }

  final EntityManager manager;
  final Archetype filter;
  int _bucketCount = 0;
  final _matches = <_Bucket>[];

  List<_Bucket> get _buckets {
    final buckets = manager._buckets;
    while (_bucketCount < buckets.length) {
      final ids = buckets[_bucketCount++];
      if (matches(ids.mask)) {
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

// A nested traversal may discover new buckets. Freeze the count so an
// exhausted iterator stays exhausted.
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
