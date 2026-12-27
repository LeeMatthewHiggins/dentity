import 'package:dentity/dentity.dart';
import 'package:test/test.dart';

class Position extends Vector2Component {
  Position(super.x, super.y);

  @override
  Position clone() => Position(x, y);
}

class Velocity extends Vector2Component {
  Velocity(super.x, super.y);

  @override
  Velocity clone() => Velocity(x, y);
}

class _EvenIds extends EntityManager {
  _EvenIds(super.storage);

  @override
  Iterable<Entity> getEntitiesMatching(Archetype archetype) =>
      super.getEntitiesMatching(archetype).where((id) => id.isEven);
}

class _Step extends System {
  _Step(this.run);
  final void Function(World world) run;

  @override
  void process(Duration delta) => run(world);
}

PackedVector2List<T> _column<T extends Vector2Component>() =>
    PackedVector2List<T>(preallocateSize: 1, growStep: 1);

World _world({List<System> systems = const []}) {
  final builder = WorldBuilder()
    ..register<Position>(storage: _column<Position>)
    ..register<Velocity>(storage: _column<Velocity>);
  return builder.build(systems: systems);
}

void _expectXY(Vector2Component vector, double x, double y) {
  expect((vector.x, vector.y), (x, y));
}

void _storageTests() {
  test('growth preserves retained values, identity and insertion order', () {
    final column = _column<Position>();
    final p = Position(1.0000000001, -4.0000000001);
    column[0] = p;
    final ids = column.indices;
    column[64] = Position(1, 2);
    column[31] = Position(3, 4);
    column[32] = Position(5, 6);
    expect(column[0], same(p));
    _expectXY(p, 1.0000000001, -4.0000000001);
    p.x = 2.5;
    column[0]!.y = 9;
    _expectXY(p, 2.5, 9);
    expect(column[-1], isNull);
    expect(column[63], isNull);
    expect(column[1000], isNull);
    column.remove(31);
    column.remove(31);
    column.remove(-1);
    column.remove(1000);
    column[31] = Position(7, 8);
    expect(ids, orderedEquals([0, 64, 32, 31]));
    expect(column.values, orderedEquals(ids.map((id) => column[id])));
    expect(column.length, 4);
  });

  test('replacing, removing and clearing detach every retained object', () {
    final column = _column<Position>();
    final first = Position(1, 2);
    final second = Position(3, 4);
    final third = Position(5, 6);
    column[0] = first;
    column[0] = second;
    _expectXY(first, 1, 2);
    first.x = 100;
    _expectXY(second, 3, 4);
    column.remove(0);
    column[0] = third;
    _expectXY(second, 3, 4);
    second.y = 200;
    _expectXY(third, 5, 6);
    column[63] = first;
    column.clear();
    expect(column, isEmpty);
    expect(column[63], isNull);
    column[0] = Position(7, 8);
    column[63] = Position(9, 10);
    _expectXY(first, 100, 2);
    _expectXY(third, 5, 6);
    first.y = 300;
    third.x = 400;
    _expectXY(column[0]!, 7, 8);
    _expectXY(column[63]!, 9, 10);
  });

  test('a vector belongs to one packed slot until detached', () {
    final column = _column<Position>();
    final other = _column<Position>();
    final p = Position(1, 2);
    final q = Position(3, 4);
    column[0] = p;
    column[1] = q;
    p.y = 7;
    column[0] = p;
    expect(column.indices, orderedEquals([0, 1]));
    _expectXY(p, 1, 7);
    expect(() => column[1] = p, throwsStateError);
    expect(() => other[0] = p, throwsStateError);
    expect(other, isEmpty);
    expect(column[1], same(q));
    _expectXY(q, 3, 4);
    column.remove(0);
    other[0] = p;
    _expectXY(other[0]!, 1, 7);
  });

  test('failed writes leave an unattached vector reusable', () {
    final fixed = PackedVector2List<Position>(preallocateSize: 1, growStep: 0);
    final p = Position(3, -2);
    expect(() => fixed[-1] = p, throwsRangeError);
    expect(() => fixed[1] = p, throwsStateError);
    expect(fixed, isEmpty);
    fixed[0] = p;
    _expectXY(fixed.single, 3, -2);
  });

  test('fixed storage rejects an oversized spawn before moving the queue', () {
    final builder = WorldBuilder()
      ..register<Position>(storage: _column<Position>)
      ..register<Velocity>(
        storage: () =>
            PackedVector2List<Velocity>(preallocateSize: 1, growStep: 0),
      );
    final world = builder.build();
    final id = world.createEntity([Position(1, 2), Velocity(3, 4)]);
    world.flushEntityQueues();
    expect(() => world.createEntity([Position(0, 0), Velocity(5, 6)]),
        throwsStateError);
    expect(world.hasPendingChanges, isFalse);
    expect(world.hasFailed, isFalse);
    expect(world.column<Position>().ids, [id]);
    expect(world.createEntity([Position(0, 0)]), 1);
    world.flushEntityQueues();
    expect(world.packedQuery2<Position, Velocity>().addScaled(1), 1);
    _expectXY(world.getComponent<Position>(id)!, 4, 6);
  });
}

void _lifetimeTests() {
  test('an existing query sees replacements, removals and recycled IDs', () {
    final world = _world();
    final packed = world.packedQuery2<Position, Velocity>();
    final ordinary = world.query2<Position, Velocity>();
    final positions = world.column<Position>();
    final first = Position(1, 2);
    final velocity = Velocity(2, -4);
    final id = world.createEntity([first, velocity]);
    final ref = world.ref(id);
    expect(packed.addScaled(1), 0);
    world.flushEntityQueues();
    expect(packed.addScaled(0.5), 1);
    _expectXY(first, 2, 0);
    first.x = 3;
    velocity.y = 8;
    ordinary.forEach((entity, p, v) {
      expect(entity, id);
      expect(p, same(first));
      expect(v, same(velocity));
      p.y += v.y;
    });
    expect(packed.addScaled(2), 1);
    _expectXY(first, 7, 24);
    final second = Position(5, 6);
    world.addComponents(id, [second]);
    expect(ref.read<Position>(world), same(second));
    first.y = 999;
    world.removeComponents(id, [Velocity]);
    expect(packed.entities, isEmpty);
    expect(packed.addScaled(1), 0);
    world.addComponents(id, [Velocity(-2, 4)]);
    velocity.x = 999;
    world.destroyEntity(id);
    expect(packed.addScaled(0.5), 1);
    _expectXY(second, 4, 8);
    world.flushEntityQueues();
    expect(packed.entities, isEmpty);
    expect(positions[id], isNull);
    final third = Position(-5, 7);
    expect(world.createEntity([third, Velocity(1, -1)]), id);
    expect(packed.addScaled(1), 0);
    world.flushEntityQueues();
    expect(world.resolve(ref), isNull);
    _expectXY(second, 4, 8);
    second.x = 999;
    expect(packed.addScaled(1), 1);
    _expectXY(positions[id]!, -4, 6);
    expect(ordinary.entities, [id]);
  });

  test('world edits keep the same instance but reject a second owner', () {
    final world = _world();
    final original = Position(-8, 2);
    final second = Position(1, 1);
    final firstId = world.createEntity([original]);
    final secondId = world.createEntity([second]);
    world.flushEntityQueues();
    original.y = -3;
    world.addComponents(firstId, [original]);
    _expectXY(original, -8, -3);
    expect(() => world.addComponents(secondId, [original]), throwsStateError);
    expect(world.getComponent<Position>(firstId), same(original));
    expect(world.getComponent<Position>(secondId), same(second));
  });
  test('pending and live clones snapshot independent vector values', () {
    final world = _world();
    final p = Position(1, 2);
    final v = Velocity(3, 4);
    final original = world.createEntity([p, v]);
    final pending = world.cloneEntity(original);
    p.y = 10;
    final packed = world.packedQuery2<Position, Velocity>();
    expect(packed.addScaled(1), 2);
    final live = world.cloneEntity(original);
    p.x = 20;
    v.y = 16;
    world.flushEntityQueues();
    expect(packed.addScaled(0.5), 3);
    _expectXY(world.getComponent<Position>(original)!, 21.5, 22);
    _expectXY(world.getComponent<Position>(pending)!, 5.5, 8);
    _expectXY(world.getComponent<Position>(live)!, 5.5, 16);
  });

  test('ordered edits keep membership stable but expose field updates', () {
    final world = _world();
    final p = Position(2, 4);
    final id = world.createEntity([p, Velocity(1, 1)]);
    final marker = world.createEntity([Position(0, 0)]);
    final query = world.packedQuery2<Position, Velocity>(autoFlush: false);
    expect(query.entities, isEmpty);
    expect(world.hasPendingChanges, isTrue);
    world.flushEntityQueues();
    world.edit(() {
      world.removeComponents(id, [Velocity]);
      world.addComponents(id, [Velocity(3, 4)]);
      world.addComponents(marker, [Velocity(1, 0)]);
      world.removeComponents(marker, [Velocity]);
      expect(query.entities, [id]);
      expect(query.addScaled(2), 1);
      _expectXY(p, 4, 6);
    });
    expect(query.addScaled(-1), 1);
    _expectXY(p, 1, 2);
    _expectXY(world.getComponent<Position>(marker)!, 0, 0);
  });
}

void _queryTests() {
  test('bulk math respects custom entity filters', () {
    final storage = ComponentManager(
      archetypeManagerFactory: ArchetypeManagerBigInt.new,
      componentArrayFactories: {
        Position: _column<Position>,
        Velocity: _column<Velocity>,
      },
    );
    final world = World(storage, _EvenIds(storage), []);
    final points = List.generate(3, (i) => Position(0, 0));
    for (final point in points) {
      world.createEntity([point, Velocity(1, 2)]);
    }
    final query = world.packedQuery2<Position, Velocity>();
    expect(query.entities, [0, 2]);
    expect(query.entities.contains(1), isFalse);
    expect(query.entities.contains(2), isTrue);
    expect(query.addScaled(1), 2);
    expect(points.map((point) => point.x), [1, 0, 1]);
  });

  test('packed arithmetic follows a regular query through holes and growth',
      () {
    final world = _world();
    final query = world.packedQuery2<Position, Velocity>();
    final positions = <Position>[];
    for (var i = 0; i < 131; i++) {
      final p = Position(i + 0.125, -i - 0.75);
      positions.add(p);
      world.createEntity([p, Velocity(i + 2.5, 1.5 - i)]);
    }
    world.flushEntityQueues();
    void compare(double scale) {
      final expected = [for (final p in positions) (p.x, p.y)];
      final ids = <Entity>[];
      world.query2<Position, Velocity>().forEach((id, p, v) {
        ids.add(id);
        expected[id] = (p.x + scale * v.x, p.y + scale * v.y);
      });
      expect(query.entities, orderedEquals(ids));
      expect(query.addScaled(scale), ids.length);
      expect([for (final p in positions) (p.x, p.y)], orderedEquals(expected));
    }

    compare(0.25);
    for (final id in [0, 31, 63, 96, 130]) {
      world.removeComponents(id, [Velocity]);
    }
    for (final id in [32, 64, 129]) {
      world.removeComponents(id, [Position]);
    }
    compare(-0.5);
    for (final id in [31, 63, 130]) {
      world.addComponents(id, [Velocity(-3, 8)]);
    }
    for (final id in [32, 64]) {
      world.addComponents(id, [positions[id]]);
    }
    compare(2);
  });

  test('one short column and an unmatched tail never produce extra rows', () {
    for (final onlyPosition in [true, false]) {
      final world = _world();
      world.createEntity([Position(1, 2), Velocity(-1, 5)]);
      for (var i = 0; i < 66; i++) {
        world.createEntity(
            [if (onlyPosition) Position(3, 7) else Velocity(3, 7)]);
      }
      final query = world.packedQuery2<Position, Velocity>();
      expect(query.addScaled(1), 1);
      _expectXY(world.getComponent<Position>(0)!, 0, 7);
      expect(query.entities, [0]);
    }
  });

  test('system boundaries publish membership before the next packed pass', () {
    final visits = <int>[];
    final world = _world(systems: [
      _Step((w) {
        final q = w.packedQuery2<Position, Velocity>();
        if (w.frameCount == 0) {
          w.destroyEntity(0);
          w.addComponents(1, [Velocity(2, -3)]);
          w.createEntity([Position(2, 4), Velocity(1, 1)]);
        }
        visits.add(q.addScaled(1));
      }),
      _Step(
          (w) => visits.add(w.packedQuery2<Position, Velocity>().addScaled(2))),
    ]);
    final removed = Position(0, 0);
    world.createEntity([removed, Velocity(1, 1)]);
    world.createEntity([Position(0, 0)]);
    world.process();
    expect(visits, [1, 1]);
    _expectXY(removed, 1, 1);
    _expectXY(world.getComponent<Position>(1)!, 4, -6);
    world.process();
    expect(visits, [1, 1, 2, 2]);
    _expectXY(world.getComponent<Position>(2)!, 5, 7);
  });

  test('an ordinary column fails binding before flushing pending spawns', () {
    final builder = WorldBuilder()
      ..register<Position>(storage: _column<Position>)
      ..register<Velocity>();
    final world = builder.build();
    final id = world.createEntity([Position(2, 1), Velocity(3, 4)]);
    expect(() => world.packedQuery2<Position, Velocity>(), throwsArgumentError);
    expect(world.hasPendingChanges, isTrue);
    expect(world.query2<Position, Velocity>().entities, [id]);
  });
  test('unregistered components cannot silently match a packed query', () {
    final world = (WorldBuilder()
          ..register<Position>(storage: _column<Position>))
        .build();
    expect(() => world.packedQuery2<Position, Velocity>(), throwsArgumentError);
  });
}

void main() {
  group('packed vector storage', _storageTests);
  group('packed vector lifetime', _lifetimeTests);
  group('packed vector queries', _queryTests);
}
