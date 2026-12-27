import 'package:dentity/dentity.dart';
import 'package:test/test.dart';

import 'test_helpers.dart';

World _world() => World.create(components: [Position, Velocity]);

class _Storage extends ComponentManager {
  _Storage()
      : super(
          archetypeManagerFactory: ArchetypeManagerBigInt.new,
          componentArrayFactories: {Position: SimpleSparseList<Position>.new},
        );

  void Function()? duringValidation;

  @override
  void validateComponents(Entity entity, Iterable<Component> components) {
    duringValidation?.call();
    super.validateComponents(entity, components);
  }
}

class _Point extends Vector2Component {
  _Point(super.x, super.y);

  @override
  _Point clone() => _Point(x, y);
}

class _Speed extends Vector2Component {
  _Speed(super.x, super.y);

  @override
  _Speed clone() => _Speed(x, y);
}

void _commitTests() {
  test('tracks committed membership, replacements and explicitly marked writes',
      () {
    final world = _world();
    final positions = world.trackChanges<Position>();
    final velocities = world.trackChanges<Velocity>();
    final id = world.createEntity([Position(1, 2)]);
    final ref = world.ref(id);
    expect(positions.drain(), isEmpty);
    expect(() => world.markChanged<Position>(id), throwsArgumentError);
    world.flushEntityQueues();
    expect(positions.drain(), [ref]);
    expect(velocities.drain(), isEmpty);
    world.addComponents(id, [Position(4, 5)]);
    expect(positions.drain(), [ref]);
    world.getComponent<Position>(id)!.x = 10;
    expect(positions.drain(), isEmpty);
    world.markChanged<Position>(id);
    world.patch<Position>(id, (p) => p.y = 3);
    expect(positions.drain(), [ref]);
    expect(ref.read<Position>(world), Position(10, 3));

    world.edit(() {
      world.removeComponents(id, [Position]);
      world.addComponents(id, [Velocity(1, 1)]);
      expect(positions.drain(), isEmpty);
      expect(velocities.drain(), isEmpty);
    });
    expect(positions.drain().single.read<Position>(world), isNull);
    expect(velocities.drain(), [ref]);
    world.removeComponents(id, [Position]);
    expect(positions.drain(), isEmpty);
    world.destroyEntity(id);
    expect(velocities.drain(), isEmpty);
    world.flushEntityQueues();
    expect(velocities.drain(), [ref]);
    expect(positions.drain(), isEmpty);
  });

  test('destruction and batch reuse retain distinct lifetime tokens', () {
    final world = _world();
    final batch = world.entityBatch([
      [Position(1, 0)],
    ])
      ..spawn();
    final id = batch[0]!;
    final previous = world.ref(id);
    world.flushEntityQueues();
    final changes = world.trackChanges<Position>();
    batch.destroy();
    world.flushEntityQueues();
    batch.spawn();
    final next = world.ref(batch[0]!);
    expect(batch[0], id);
    world.flushEntityQueues();
    expect(changes.drain(), [previous, next]);
    expect(previous.read<Position>(world), isNull);
    expect(next.read<Position>(world), same(batch.componentsAt(0).single));
  });

  test('discarded pending spawns and pending component removals are silent',
      () {
    final world = _world();
    final changes = world.trackChanges<Position>();
    final id = world.createEntity([Position(1, 0)]);
    world.destroyEntity(id);
    world.entityManager.processDeletionQueue();
    expect(changes.drain(), isEmpty);
    final next = world.createEntity([Position(1, 0)]);
    world.removeComponents(next, [Position]);
    world.flushEntityQueues();
    expect(changes.drain(), isEmpty);
  });
}

void _consumerTests() {
  test('independent drains include existing rows only on request', () {
    final world = _world();
    final id = world.createEntity([Position(1, 0)]);
    world.flushEntityQueues();
    final pending = world.createEntity([Position(2, 0)]);
    final changes = world.trackChanges<Position>(includeExisting: true);
    final other = world.trackChanges<Position>();
    expect(other.drain(), isEmpty);
    expect(changes.drain(), [world.ref(id)]);
    world.flushEntityQueues();
    final snapshot = changes.drain();
    for (final ref in snapshot) {
      world.markChanged<Position>(world.resolve(ref)!);
      world.markChanged<Position>(id);
    }
    expect(snapshot, [world.ref(pending)]);
    expect(changes.drain(), [world.ref(pending), world.ref(id)]);
    changes.dispose();
    changes.dispose();
    expect(changes.drain, throwsStateError);
    expect(other.drain(), [world.ref(pending), world.ref(id)]);
    world.markChanged<Position>(id);
    expect(other.drain(), [world.ref(id)]);
  });

  test('packed operations signal only changed targets, including late tracking',
      () {
    final builder = WorldBuilder()
      ..register<_Point>(storage: PackedVector2List<_Point>.new)
      ..register<_Speed>(storage: PackedVector2List<_Speed>.new);
    final world = builder.build();
    final id = world.createEntity([_Point(0, 2), _Speed(4, 1)]);
    world.createEntity([_Point(0, 0)]);
    world.createEntity([_Speed(3, 3)]);
    final query = world.packedQuery2<_Point, _Speed>();
    final speeds = world.trackChanges<_Speed>();
    expect(query.addScaled(1), 1);
    final points = world.trackChanges<_Point>();
    expect(query.addScaled(2), 1);
    expect(points.drain(), [world.ref(id)]);
    expect(speeds.drain(), isEmpty);
    expect(world.getComponent<_Point>(id)!.x, 12);
    points.dispose();
    expect(query.addScaled(1), 1);
    expect(speeds.drain(), isEmpty);
  });
}

void _filteredPackedTests() {
  test('packed exclusions follow tag edits and mark only matched rows', () {
    final world = (WorldBuilder()
          ..register<_Point>(storage: PackedVector2List<_Point>.new)
          ..register<_Speed>(storage: PackedVector2List<_Speed>.new)
          ..register<OtherComponent>())
        .build();
    final visible = world.createEntity([_Point(0, 1), _Speed(1, 1)]);
    final hidden =
        world.createEntity([_Point(2, 3), _Speed(2, 2), OtherComponent()]);
    final packed =
        world.packedQuery2<_Point, _Speed>(exclude: {OtherComponent});
    expect(packed.addScaled(1), 1);
    expect(world.getComponent<_Point>(hidden)!.x, 2);
    world.addComponents(visible, [OtherComponent()]);
    world.removeComponents(hidden, [OtherComponent]);
    final changes = world.trackChanges<_Point>();
    expect(packed.addScaled(1), 1);
    expect(changes.drain(), [world.ref(hidden)]);
    expect(world.getComponent<_Point>(visible)!.x, 1);
    changes.dispose();
  });
}

void _failureTests() {
  test('preflight errors never record changes or consume pending marks', () {
    final storage = _Storage();
    final world = World(storage, EntityManager(storage), []);
    final changes = world.trackChanges<Position>();
    final id = world.createEntity([Position(1, 1)]);
    world.flushEntityQueues();
    storage.duringValidation = () {
      expect(changes.drain, throwsStateError);
      expect(() => world.markChanged<Position>(id), throwsStateError);
      expect(() => world.trackChanges<Position>(), throwsStateError);
      throw StateError('reject');
    };
    expect(() => world.createEntity([Position(2, 2)]), throwsStateError);
    expect(changes.drain(), [world.ref(id)]);
    expect(() => world.addComponents(id, [Position(2, 2)]), throwsStateError);
    expect(changes.drain(), isEmpty);
    expect(world.hasFailed, isFalse);
  });

  test('failed edits block new writes and drains but allow disposal', () {
    final world = _world();
    final changes = world.trackChanges<Position>();
    expect(() => world.trackChanges<OtherComponent>(), throwsArgumentError);
    expect(() => world.patch<Position>(92, (_) => fail('missing')),
        throwsArgumentError);
    final id = world.createEntity([Position(1, 0)]);
    world.flushEntityQueues();
    changes.drain();
    expect(
        () => world.patch<Position>(id, (p) {
              p.x = 4;
              throw StateError('partial field edit');
            }),
        throwsStateError);
    expect(changes.drain().single.read<Position>(world)!.x, 4);
    expect(
        () => world.edit(() {
              world.patch<Position>(id, (p) => p.x = 7);
              throw StateError('failed step');
            }),
        throwsStateError);
    expect(changes.drain, throwsStateError);
    expect(() => world.trackChanges<Position>(), throwsStateError);
    expect(() => world.markChanged<Position>(id), throwsStateError);
    expect(() => world.patch<Position>(id, (_) {}), throwsStateError);
    changes.dispose();
  });
}

void main() {
  _commitTests();
  _consumerTests();
  _failureTests();
  _filteredPackedTests();
}
