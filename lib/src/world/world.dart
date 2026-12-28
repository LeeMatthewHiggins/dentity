import 'dart:collection';
import 'dart:typed_data';

import '../archetype/archetype.dart';
import '../archetype/archetype_manager_big_int.dart';
import '../sparse_list/contiguous_sparse_list.dart';
import '../sparse_list/sparse_list.dart';
import '../stats/stats.dart';

part '../component/component.dart';
part '../component/packed_vector.dart';
part '../entity/entity.dart';
part '../entity/entity_batch.dart';
part '../entity/entity_view.dart';
part '../entity/entity_ref.dart';
part '../system.dart';
part 'world_builder.dart';

/// An ordered simulation. Call [process] once per simulation step.
class World {
  static final _claimedManagers = Expando<bool>();

  EntityManager get entityManager => _entityManager;
  final EntityManager _entityManager;
  final ComponentManager _componentManager;
  final List<System> _systems;
  final WorldStats? stats;
  Duration _worldTime = Duration.zero;
  int _frameCount = 0;
  bool _busy = false;

  /// True while stepping the world or draining its queues.
  bool get isProcessing =>
      _busy ||
      _entityManager._runningSystem ||
      _entityManager._flushing ||
      _entityManager._writingColumns;

  /// A failed world is for inspection only. Rebuild it before continuing.
  bool get hasFailed => _entityManager.hasFailed;

  /// Whether any spawns, deletions or ordered membership edits are waiting.
  bool get hasPendingChanges => _entityManager.hasPendingChanges;

  /// Capture this lifetime, including a spawn awaiting its first flush.
  EntityRef ref(Entity entity) => _entityManager._ref(entity);

  /// Return the live ID, or null for a pending, expired or foreign reference.
  Entity? resolve(EntityRef ref) =>
      _entityManager._owns(ref) && _entityManager.hasEntity(ref._slot)
          ? ref._slot
          : null;

  Duration get worldTime => _worldTime;
  int get frameCount => _frameCount;

  /// Bind a read-only column once. This never flushes pending entities.
  ComponentColumn<T> column<T extends Component>() {
    final column = _componentManager.getComponentArray(T);
    if (column == null) throw ArgumentError('Unregistered component $T');
    return ComponentColumn<T>._(column);
  }

  /// Apply membership edits in order at the end of [changes]. This lets
  /// callers safely edit a live view outside a system. Spawns and deletions
  /// still need a flush. A thrown error fails the world just like a system.
  void edit(void Function() changes) {
    if (isProcessing) throw StateError('Cannot nest a structural edit');
    _entityManager._runEdits(changes);
  }

  /// Use contiguous storage for the given concrete component types.
  /// Use [WorldBuilder] for typed storage or [World] for custom managers.
  factory World.create({
    required Iterable<Type> components,
    Iterable<System> systems = const [],
    int initialCapacity = 64,
    bool enableStats = false,
  }) {
    RangeError.checkNotNegative(initialCapacity, 'initialCapacity');
    final types = <Type>{};
    for (final type in components) {
      if (!types.add(type)) {
        throw ArgumentError('Duplicate registration: $type');
      }
    }
    final storage = ComponentManager(
      archetypeManagerFactory: ArchetypeManagerBigInt.new,
      componentArrayFactories: {
        for (final type in types)
          type: () => ContiguousSparseList<Component>(
              preallocateSize: initialCapacity, growStep: 256),
      },
    );
    return World(storage, EntityManager(storage), systems.toList(),
        enableStats: enableStats);
  }

  /// Takes exclusive ownership of the entity manager and its storage.
  /// Use fresh managers for each world, including after failed system setup.
  World(
    this._componentManager,
    this._entityManager,
    List<System> systems, {
    bool enableStats = false,
  })  : _systems = List.unmodifiable(systems),
        stats = enableStats ? WorldStats() : null {
    if (!identical(_entityManager.componentManager, _componentManager)) {
      throw ArgumentError('Both managers must use the same component storage');
    }
    if (_claimedManagers[_entityManager] == true) {
      throw StateError('Create a fresh EntityManager for each World');
    }
    // System attachment can expose this world to user code, even if it throws.
    _claimedManagers[_entityManager] = true;
    _entityManager.setStats(stats?.entities, stats?.archetypes);
    for (final system in _systems) {
      system.attachWorld(this);
    }
  }

  /// Commit pending creations and deletions without advancing simulation time.
  void flushEntityQueues() {
    if (isProcessing) throw StateError('Cannot flush during a world update');
    _entityManager._checkHealthy();
    _busy = true;
    try {
      _entityManager.processCreationQueue();
      _entityManager.processDeletionQueue();
      if (stats != null) _entityManager.updateArchetypeStats();
    } catch (_) {
      _entityManager._failed = true;
      rethrow;
    } finally {
      _busy = false;
    }
  }

  /// Apply creations, then run systems in order. Changes to fields are immediate.
  /// Component membership and deletions commit between systems. Spawns inside
  /// a system wait for the next step or an explicit flush outside the step.
  ///
  /// If a system or commit throws, [hasFailed] becomes true. Rebuild from
  /// a known state. Earlier writes can remain visible and retries throw.
  void process({Duration delta = const Duration(milliseconds: 16)}) {
    if (isProcessing) throw StateError('Cannot re-enter World.process');
    if (delta.isNegative) throw ArgumentError.value(delta, 'delta');
    _entityManager._checkHealthy();
    _busy = true;
    try {
      _entityManager.processCreationQueue();
      if (_systems.isEmpty) _entityManager.processDeletionQueue();
      for (final system in _systems) {
        if (stats == null) {
          _entityManager.runSystem(system, delta);
        } else {
          final record = stats!.getOrCreateSystemStats(system.name);
          final count = system is EntitySystem
              ? system.view.length
              : _entityManager.entityCount;
          final stopwatch = Stopwatch()..start();
          _entityManager.runSystem(system, delta);
          stopwatch.stop();
          record.recordExecution(stopwatch.elapsed, count);
        }
        _entityManager.processDeletionQueue();
      }
      _worldTime += delta;
      _frameCount++;
      if (stats != null) {
        _entityManager.updateArchetypeStats();
        stats!.setFrameCount(stats!.frameCount + 1);
        stats!.setWorldTime(stats!.worldTime + delta);
      }
    } catch (_) {
      _entityManager._failed = true;
      rethrow;
    } finally {
      _busy = false;
    }
  }

  Entity createEntity(Iterable<Component> components) =>
      _entityManager.createEntity(components);

  T? getComponent<T extends Component>(Entity entity) =>
      _componentManager.getComponent<T>(entity);

  Entity cloneEntity(Entity entity) => _entityManager.cloneEntity(entity);

  void addComponents(Entity entity, Iterable<Component> components) =>
      _entityManager.addComponents(entity, components);
  void removeComponents(Entity entity, Iterable<Type> componentTypes) =>
      _entityManager.removeComponents(entity, componentTypes);
  void destroyEntity(Entity entity) => _entityManager.destroyEntity(entity);

  /// The first matching system, or null if none is installed.
  T? getSystem<T extends System>() {
    for (final system in _systems) {
      if (system is T) return system;
    }
    return null;
  }
}

extension EntityViewOnWorld on World {
  /// Live view. Outside systems the default also commits pending creations.
  EntityView view(Archetype archetype, {bool autoFlush = true}) {
    if (autoFlush && !isProcessing) {
      _entityManager._checkHealthy();
      _busy = true;
      try {
        _entityManager.processCreationQueue();
        if (stats != null) _entityManager.updateArchetypeStats();
      } finally {
        _busy = false;
      }
    }
    return _entityManager.getOrCreateView(archetype);
  }

  /// Read committed membership without running callbacks or applying spawns.
  EntityView committedView(Set<Type> types) =>
      viewForTypes(types, autoFlush: false);

  EntityView viewForTypes(Set<Type> types, {bool autoFlush = true}) =>
      view(_componentManager.archetypeManager.getArchetype(types),
          autoFlush: autoFlush);

  /// Bind two component columns once and reuse the query across frames.
  Query2<A, B> query2<A extends Component, B extends Component>(
      {bool autoFlush = true}) {
    final view = viewForTypes({A, B}, autoFlush: autoFlush);
    return Query2._(view, _componentManager.getComponentArray(A)!,
        _componentManager.getComponentArray(B)!);
  }
}

/// Iterates only live entities with both components. The query holds the
/// storage columns, never per-entity references, so ID reuse is safe.
/// As with [EntityView], change membership during a system or after iteration.
class Query2<A extends Component, B extends Component> {
  final EntityView entities;
  final SparseList<Component> _a;
  final SparseList<Component> _b;

  Query2._(this.entities, this._a, this._b);

  @pragma('vm:prefer-inline')
  void forEach(void Function(Entity entity, A a, B b) visit) {
    final a = _a;
    final b = _b;
    final ids = entities._entities;
    if (ids is _MatchingEntities) {
      // Typed stores establish the element types once for the entire loop.
      // World.create and custom stores can use the checked fallback below.
      if (a is ContiguousSparseList<A> && b is ContiguousSparseList<B>) {
        for (final bucket in ids._buckets) {
          for (final id in bucket) {
            visit(id, a[id]!, b[id]!);
          }
        }
        return;
      }
      for (final bucket in ids._buckets) {
        for (final id in bucket) {
          visit(id, a[id] as A, b[id] as B);
        }
      }
    } else {
      for (final id in ids) {
        visit(id, a[id] as A, b[id] as B);
      }
    }
  }
}
