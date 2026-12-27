import 'package:dentity/dentity.dart';
import 'package:test/test.dart';

import 'test_helpers.dart';

World _world([List<System> systems = const []]) => World.create(
      components: [Position, Velocity, OtherComponent],
      systems: systems,
      enableStats: true,
    );

class _Step extends System {
  final void Function(World) run;
  _Step(this.run);

  @override
  void process(Duration delta) => run(world);
}

class _Listener implements EntityManagerListener {
  void Function(Entity)? created;
  void Function(Entity)? destroying;
  final changes = <Entity>[];

  @override
  void onEntityCreated(Entity entity) => created?.call(entity);

  @override
  void onEntityWillDestroy(Entity entity) => destroying?.call(entity);

  @override
  void onEntityArchetypeChanged(
      Entity entity, Archetype newArchetype, Archetype oldArchetype) {
    changes.add(entity);
  }
}

class _Counted extends Component {
  int clones = 0;

  @override
  _Counted clone() {
    clones++;
    return _Counted();
  }

  @override
  int compareTo(covariant _Counted other) => 0;
}

void main() {
  test('replacement and removal keep unrelated components in live views', () {
    final world = _world();
    final positions = world.viewForTypes({Position});
    final both = world.viewForTypes({Position, Velocity});
    final observer = _Listener();
    world.entityManager.addObserver(observer);
    final id = world.createEntity([Position(1, 2)]);
    world.flushEntityQueues();
    world.addComponents(id, [Velocity(3, 4)]);
    expect(positions.toList(), [id]);
    expect(both.toList(), [id]);
    expect(positions.length, 1);
    world.addComponents(id, [Position(7, 8)]);
    expect(world.getComponent<Position>(id)!.x, 7);
    expect(world.getComponent<Velocity>(id)!.x, 3);
    expect(both.single, id);
    world.removeComponents(id, [Position]);
    expect(positions, isEmpty);
    expect(both, isEmpty);
    expect(world.viewForTypes({Velocity}).single, id);
    expect(observer.changes, [id, id]);
  });

  test('a pending entity can be edited and cloned without becoming live', () {
    final world = _world();
    final observer = _Listener();
    world.entityManager.addObserver(observer);
    final source = Position(1, 2);
    final components = <Component>[source, Velocity(0, 0)];
    final id = world.createEntity(components);
    components.clear();
    world.removeComponents(id, [Velocity]);
    world.addComponents(id, [OtherComponent()]);
    final clone = world.cloneEntity(id);
    source.x = 20;
    expect(world.entityManager.entityCount, 0);
    expect(world.getComponent<Position>(id), isNull);
    world.flushEntityQueues();
    expect(observer.changes, isEmpty);
    expect(world.entityManager.entityCount, 2);
    expect(
        world.viewForTypes({Position, OtherComponent}).toList(), [id, clone]);
    expect(world.viewForTypes({Velocity}), isEmpty);
    expect(world.getComponent<Position>(clone)!.x, 1);
    final next = world.cloneEntity(id);
    source.x = 30;
    world.flushEntityQueues();
    expect(world.getComponent<Position>(next)!.x, 20);
  });

  test('lazy component batches and prefab clones run once', () {
    final world = World.create(components: [_Counted, Position]);
    final template = _Counted();
    final factory = EntityFactory(prefabs: [
      EntityPrefab(name: 'car', components: {template}),
    ]);
    final car = factory.fabricate('car', world);
    var reads = 0;
    Iterable<Component> once() sync* {
      if (++reads > 1) fail('read a second time');
      yield Position(1, 1);
    }

    final other = world.createEntity(once());
    world.flushEntityQueues();
    expect(template.clones, 1);
    expect(world.getComponent<_Counted>(car), isNot(same(template)));
    expect(world.getComponent<Position>(other)!.x, 1);
    reads = 0;
    world.addComponents(car, once());
    expect(world.viewForTypes({_Counted, Position}).single, car);
  });

  test('unknown types and IDs cannot partially mutate storage or views', () {
    final world = _world();
    final manager = world.entityManager.componentManager;
    expect(() => world.createEntity([_Counted()]), throwsArgumentError);
    final id = world.createEntity([Position(1, 0)]);
    world.flushEntityQueues();
    expect(() => world.addComponents(id, [Velocity(2, 0), _Counted()]),
        throwsArgumentError);
    expect(() => world.removeComponents(id, [Position, _Counted]),
        throwsArgumentError);
    expect(() => manager.addComponents(id, [Velocity(2, 0), _Counted()]),
        throwsArgumentError);
    expect(() => manager.removeComponentsByType(id, [Position, _Counted]),
        throwsArgumentError);
    expect(world.getComponent<Velocity>(id), isNull);
    expect(world.getComponent<Position>(id)!.x, 1);
    expect(world.viewForTypes({Position}).single, id);
    world.destroyEntity(id);
    world.flushEntityQueues();
    expect(() => world.cloneEntity(id), throwsArgumentError);
    expect(
        () => world.addComponents(id, [Position(3, 0)]), throwsArgumentError);
    expect(() => world.removeComponents(id, [Position]), throwsArgumentError);
    expect(world.entityManager.entityCount, 0);
    world.destroyEntity(id);
    final reused = world.createEntity([Position(9, 0)]);
    world.flushEntityQueues();
    expect(reused, id);
    expect(world.getComponent<Position>(reused)!.x, 9);
  });

  test('changing archetype before deletion does not strand a fixed slot', () {
    final storage = ComponentManager(
      componentArrayFactories: {
        Position: () =>
            ContiguousSparseList<Position>(preallocateSize: 1, growStep: 0),
        Velocity: () =>
            ContiguousSparseList<Velocity>(preallocateSize: 1, growStep: 0),
      },
      archetypeManagerFactory: ArchetypeManagerBigInt.new,
    );
    final world = World(storage, EntityManager(storage), [], enableStats: true);
    final movers = world.query2<Position, Velocity>();
    for (var i = 0; i < 100; i++) {
      final id = world.createEntity([Position(i.toDouble(), 0)]);
      expect(id, 0);
      world.flushEntityQueues();
      expect(movers.entities, isEmpty);
      expect(world.getComponent<Velocity>(id), isNull);
      world.addComponents(id, [Velocity(2, 1)]);
      expect(movers.entities.single, id);
      movers.forEach((_, p, v) => expect(p.x + v.x, i + 2));
      world.destroyEntity(id);
      world.flushEntityQueues();
      expect(movers.entities, isEmpty);
      expect(world.stats!.archetypes.totalInRecycleBin, 1);
    }
    expect(world.stats!.entities.recycledCount, 99);
  });

  test('reuse finds a compatible ID behind an oversized free slot', () {
    final storage = ComponentManager(
      componentArrayFactories: {
        Position: () => SimpleSparseList<Position>(),
        Velocity: () =>
            ContiguousSparseList<Velocity>(preallocateSize: 1, growStep: 0),
      },
      archetypeManagerFactory: ArchetypeManagerBigInt.new,
    );
    final world = World(storage, EntityManager(storage), [], enableStats: true);
    final low = world.createEntity([Position(0, 0)]);
    final high = world.createEntity([Position(1, 1)]);
    world.flushEntityQueues();
    world.destroyEntity(high);
    world.flushEntityQueues();
    expect(() => world.createEntity([Velocity(1, 1)]), throwsStateError);
    world.destroyEntity(low);
    world.flushEntityQueues();
    expect(world.createEntity([Velocity(2, 2)]), low);
    expect(world.createEntity([Position(3, 3)]), high);
    world.flushEntityQueues();
    expect(world.stats!.archetypes.totalInRecycleBin, 0);
    expect(world.viewForTypes({Position}).single, high);
    expect(world.viewForTypes({Velocity}).single, low);
  });

  test('a fixed store rejects a batch before writing the first component', () {
    final components = ComponentManager(
      componentArrayFactories: {
        Position: () => SimpleSparseList<Position>(),
        Velocity: () =>
            ContiguousSparseList<Velocity>(preallocateSize: 0, growStep: 0),
      },
      archetypeManagerFactory: ArchetypeManagerBigInt.new,
    );
    final manager = EntityManager(components);
    expect(() => manager.createEntity([Position(0, 0), Velocity(1, 1)]),
        throwsStateError);
    final id = manager.createEntity([Position(2, 0)]);
    expect(id, 0);
    manager.processCreationQueue();
    expect(() => manager.addComponents(id, [Position(7, 0), Velocity(0, 1)]),
        throwsStateError);
    expect(components.getComponent<Position>(id)!.x, 2);
    expect(manager.viewForTypes({Velocity}), isEmpty);
  });

  test('structural changes stay ordered and visible to the next system', () {
    final visits = <Entity>[];
    final world = _world([
      _Step((world) {
        for (final id in world.viewForTypes({Position, Velocity})) {
          visits.add(id);
          world.entityManager.removeComponents(id, [Velocity]);
          final batch = [Velocity(42, 0)];
          world.addComponents(id, batch);
          batch.clear();
          world.addComponents(id, [OtherComponent()]);
          expect(world.getComponent<Velocity>(id)!.x, 0);
        }
      }),
      _Step((world) {
        final next = world.viewForTypes({Position, Velocity, OtherComponent});
        expect(next.toList(), visits);
        for (final id in next) {
          expect(world.getComponent<Velocity>(id)!.x, 42);
        }
      }),
    ]);
    for (var i = 0; i < 50; i++) {
      world.createEntity([Position(i.toDouble(), 0), Velocity(0, 1)]);
    }
    world.process();
    expect(visits.toSet().length, 50);
  });

  test('a spawn destroyed in the same system never appears next frame', () {
    late Entity id;
    final world = _world([
      _Step((world) {
        id = world.createEntity([Position(1, 2)]);
        world.entityManager.processCreationQueue();
        expect(world.entityManager.hasEntity(id), isFalse);
        world.destroyEntity(id);
        world.destroyEntity(id);
        world.entityManager.processDeletionQueue();
      }),
    ]);
    world.process();
    world.flushEntityQueues();
    expect(world.viewForTypes({Position}), isEmpty);
    expect(world.stats!.entities.creationQueueSize, 0);
    expect(world.stats!.entities.deletionQueueSize, 0);
    expect(world.stats!.entities.totalCreated, 0);
    expect(world.stats!.entities.totalDestroyed, 0);
    expect(world.createEntity([Position(1, 2)]), id);
  });

  test('observer requests and subscriptions cannot invalidate a drain', () {
    final world = _world();
    final manager = world.entityManager;
    final first = _Listener();
    final second = _Listener();
    final events = <Entity>[];
    first.created = (id) {
      events.add(id);
      manager.removeObserver(first);
      manager.addObserver(second);
      world.createEntity([Position(3, 0)]);
      manager.processCreationQueue();
    };
    second.created = events.add;
    manager.addObserver(first);
    final a = world.createEntity([Position(1, 0)]);
    final b = world.createEntity([Position(2, 0)]);
    world.flushEntityQueues();
    expect(events, [a, b]);
    expect(world.stats!.entities.creationQueueSize, 1);
    world.flushEntityQueues();
    expect(events.length, 3);
    second.destroying = (id) {
      world.destroyEntity(b);
      manager.processDeletionQueue();
    };
    world.destroyEntity(a);
    world.flushEntityQueues();
    expect(manager.hasEntity(a), isFalse);
    expect(manager.hasEntity(b), isTrue);
    world.flushEntityQueues();
    expect(manager.hasEntity(b), isFalse);
    expect(manager.entityCount, 1);
  });
}
