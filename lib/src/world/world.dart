import 'package:dentity/dentity.dart';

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

  Duration get worldTime => _worldTime;
  int get frameCount => _frameCount;

  /// Use contiguous storage for the given concrete component types.
  /// For custom storage or archetypes, use the original [World] constructor.
  factory World.create({
    required Iterable<Type> components,
    Iterable<System> systems = const [],
    int initialCapacity = 64,
    bool enableStats = false,
  }) {
    RangeError.checkNotNegative(initialCapacity, 'initialCapacity');
    final storage = ComponentManager(
      archetypeManagerFactory: ArchetypeManagerBigInt.new,
      componentArrayFactories: {
        for (final type in components)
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
    if (_busy) throw StateError('Cannot flush during a world update');
    _busy = true;
    try {
      _entityManager.processCreationQueue();
      _entityManager.processDeletionQueue();
      if (stats != null) _entityManager.updateArchetypeStats();
    } finally {
      _busy = false;
    }
  }

  /// Apply creations, then run systems in order. Changes to fields are immediate.
  /// Component membership and deletions commit between systems. Spawns inside
  /// a system wait for the next step or an explicit flush outside the step.
  void process({Duration delta = const Duration(milliseconds: 16)}) {
    if (_busy) throw StateError('Cannot re-enter World.process');
    if (delta.isNegative) throw ArgumentError.value(delta, 'delta');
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
    if (autoFlush && !_busy) {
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

  void forEach(void Function(Entity entity, A a, B b) visit) {
    final a = _a;
    final b = _b;
    for (final id in entities) {
      visit(id, a[id] as A, b[id] as B);
    }
  }
}
