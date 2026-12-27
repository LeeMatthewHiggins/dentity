import 'package:dentity/dentity.dart';
import 'package:test/test.dart';

import 'test_helpers.dart';

World _world({List<System> systems = const []}) {
  final storage = ComponentManager(
    componentArrayFactories: {
      Position: SimpleSparseList<Position>.new,
      Velocity: SimpleSparseList<Velocity>.new,
    },
    archetypeManagerFactory: ArchetypeManagerBigInt.new,
  );
  return World(storage, EntityManager(storage), systems, enableStats: true);
}

class _Read extends EntitySystem {
  final seen = <Entity>[];
  @override
  Set<Type> get filterTypes => {Position, Velocity};

  @override
  void processEntity(Entity entity,
      ComponentManagerReadOnlyInterface componentManager, Duration delta) {
    seen.add(entity);
  }
}

class _Mutate extends EntitySystem {
  final counts = <int>[];
  @override
  Set<Type> get filterTypes => {Position};

  @override
  void processEntity(Entity entity,
      ComponentManagerReadOnlyInterface componentManager, Duration delta) {
    world.addComponents(entity, [Velocity(1, 2)]);
    world.createEntity([Position(2, 3)]);
    counts.add(world.viewForTypes({Position}).length);
  }
}

class _Nested extends System {
  bool inside = false;
  @override
  void process(Duration delta) {
    if (inside) return;
    inside = true;
    expect(() => world.process(), throwsStateError);
    expect(world.flushEntityQueues, throwsStateError);
    inside = false;
  }
}

void main() {
  test('a world with no systems still drains deletion requests', () {
    final world = _world();
    final id = world.createEntity([Position(1, 1)]);
    world.process();
    world.destroyEntity(id);
    world.process();
    expect(world.entityManager.hasEntity(id), isFalse);
    expect(world.getComponent<Position>(id), isNull);
    expect(world.stats!.entities.activeCount, 0);
  });

  test('a missing optional system returns null', () {
    expect(_world().getSystem<_Read>(), isNull);
  });

  test('a misspelled component cannot expose every entity', () {
    final world = _world();
    world.createEntity([Position(1, 1)]);
    final registry = world.entityManager.componentManager.archetypeManager;
    expect(registry.matches([Position, OtherComponent]), isFalse);
    expect(() => world.viewForTypes({OtherComponent}), throwsArgumentError);
    expect(world.viewForTypes({}).length, 1);
  });

  test('membership includes all previous components and live views update', () {
    final world = _world();
    final id = world.createEntity([Position(1, 1)]);
    final position = world.viewForTypes({Position});
    final both = world.viewForTypes({Velocity, Position});
    world.addComponents(id, [Velocity(1, 1)]);
    expect(position, [id]);
    expect(both, [id]);
    world.removeComponents(id, [Velocity]);
    expect(position, [id]);
    expect(both, isEmpty);
  });

  test('system edits commit between systems, spawns wait for next tick', () {
    final mutate = _Mutate();
    final read = _Read();
    final world = _world(systems: [mutate, read]);
    final ids = List.generate(4, (i) => world.createEntity([Position(0, 0)]));
    world.process();
    expect(mutate.counts, [4, 4, 4, 4]);
    expect(read.seen, unorderedEquals(ids));
    expect(world.stats!.entities.creationQueueSize, 4);
    expect(world.viewForTypes({Position}).length, 8);
  });

  test('reset preserves live gauges and measures a new interval', () {
    final world = _world(systems: [_Read()]);
    final id = world.createEntity([Position(0, 0)]);
    world.createEntity([Position(0, 0), Velocity(1, 2)]);
    world.process();
    final stats = world.stats!;
    expect(stats.systems.single.totalEntitiesProcessed, 1);
    world.destroyEntity(id);
    stats.reset();
    expect(stats.entities.deletionQueueSize, 1);
    expect(stats.entities.activeCount, 2);
    world.process(delta: const Duration(microseconds: 8333));
    expect(stats.entities.activeCount, 1);
    expect(stats.archetypes.totalEntities, 1);
    expect(stats.frameCount, 1);
    expect(stats.worldTime.inMicroseconds, 8333);
    expect(world.frameCount, 2);
    expect(world.worldTime.inMicroseconds, 24333);
  });

  test('manual flush updates archetype gauges and snapshots are immutable', () {
    final world = _world();
    world.createEntity([Position(1, 1)]);
    world.flushEntityQueues();
    final snapshot = world.stats!.snapshot();
    expect(snapshot.archetypes.totalEntities, 1);
    expect(snapshot.archetypes.entityCounts.clear, throwsUnsupportedError);
    expect(snapshot.systems.clear, throwsUnsupportedError);
    expect(SystemStats('idle').minTime, Duration.zero);
  });

  test('systems and component storage cannot be swapped by the caller', () {
    final systems = <System>[_Read()];
    final world = _world(systems: systems);
    systems.clear();
    expect(world.getSystem<_Read>(), isNotNull);
    final other = _world();
    expect(
        () => World(
            other.entityManager.componentManager, world.entityManager, []),
        throwsArgumentError);
  });

  test('a standalone manager exclusively owns its component storage', () {
    final storage = ComponentManager(
      componentArrayFactories: {Position: SimpleSparseList<Position>.new},
      archetypeManagerFactory: ArchetypeManagerBigInt.new,
    );
    final manager = EntityManager(storage);
    final position = Position(1, 2);
    final id = manager.createEntity([position]);
    manager.processCreationQueue();
    expect(() => EntityManager(storage), throwsStateError);

    final world = World(storage, manager, []);
    expect(world.getComponent<Position>(id), same(position));
    expect(world.viewForTypes({Position}), [id]);
  });

  test('a second world cannot redirect entity statistics', () {
    final world = _world();
    final manager = world.entityManager;
    expect(
        () => World(manager.componentManager, manager, []), throwsStateError);
    world.createEntity([Position(1, 2)]);
    world.process();
    expect(world.stats!.entities.activeCount, 1);
    expect(world.stats!.entities.creationQueueSize, 0);
  });

  test('nested steps are rejected, failure does not poison the next step', () {
    final world = _world(systems: [_Nested()]);
    expect(() => world.process(delta: const Duration(seconds: -1)),
        throwsArgumentError);
    world.process();
    expect(world.frameCount, 1);
  });
}
