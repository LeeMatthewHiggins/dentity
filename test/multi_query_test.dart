import 'package:dentity/dentity.dart';
import 'package:test/test.dart';

import 'test_helpers.dart';

class _Engine extends OtherComponent {}

class _Driver extends OtherComponent {}

class _Tyres extends OtherComponent {}

class _Fuel extends OtherComponent {}

class _Parked extends OtherComponent {}

class _Wrecked extends OtherComponent {}

World _garage({bool typed = false, List<System> systems = const []}) {
  if (!typed) {
    return World.create(
      components: [
        Position,
        Velocity,
        _Engine,
        _Driver,
        _Tyres,
        _Fuel,
        _Parked,
        _Wrecked
      ],
      initialCapacity: 1,
      systems: systems,
    );
  }
  return (WorldBuilder()
        ..register<Position>()
        ..register<Velocity>()
        ..register<_Engine>()
        ..register<_Driver>()
        ..register<_Tyres>()
        ..register<_Fuel>()
        ..register<_Parked>()
        ..register<_Wrecked>())
      .build(systems: systems);
}

List<Component> _car() => [Position(0, 0), Velocity(3, 1), _Engine()];

class _Step extends System {
  _Step(this.run);
  final void Function(World) run;

  @override
  void process(Duration delta) => run(world);
}

void main() {
  for (final typed in [false, true]) {
    group(typed ? 'WorldBuilder' : 'World.create', () {
      test(
          'bound queries and groups follow membership, replacements and ID reuse',
          () {
        final world = _garage(typed: typed);
        const exclude = {_Parked, _Wrecked};
        final query =
            world.query3<Position, Velocity, _Engine>(exclude: exclude);
        final group =
            world.group3<Position, Velocity, _Engine>(exclude: exclude);

        void check(List<Entity> expected) {
          final visits = <Entity>[];
          void visit(Entity id, Position p, Velocity v, _Engine engine) {
            visits.add(id);
            expect(p, same(world.getComponent<Position>(id)));
            expect(v, same(world.getComponent<Velocity>(id)));
            expect(engine, same(world.getComponent<_Engine>(id)));
          }

          expect(query.entities, unorderedEquals(expected));
          expect(group.entities, unorderedEquals(expected));
          query.forEach(visit);
          expect(visits, unorderedEquals(expected));
          visits.clear();
          group.forEach(visit);
          expect(visits, unorderedEquals(expected));
        }

        check([]);
        final a = world.createEntity(_car());
        final b = world.createEntity([..._car(), _Driver()]);
        final c = world.createEntity([..._car(), _Parked(), _Wrecked()]);
        world.flushEntityQueues();
        check([a, b]);
        world.addComponents(a, [Velocity(9, 0)]);
        check([a, b]);
        world.removeComponents(c, [_Parked]);
        world.removeComponents(a, [_Engine]);
        check([b]);
        world.addComponents(a, [_Engine()]);
        world.removeComponents(c, [_Wrecked]);
        check([a, b, c]);
        world.edit(() {
          group.forEach((id, p, v, engine) {
            if (id != a) world.addComponents(id, [_Parked()]);
          });
          check([a, b, c]);
        });
        check([a]);
        world.destroyEntity(a);
        world.flushEntityQueues();
        check([]);
        world.entityManager.clearViewCache();
        expect(world.createEntity(_car()), a);
        world.flushEntityQueues();
        check([a]);
        world.removeComponents(b, [_Parked]);
        check([a, b]);
      });

      test('four to six columns arrive in requested order and skip parked cars',
          () {
        final world = _garage(typed: typed);
        final row = [..._car(), _Tyres(), _Driver(), _Fuel()];
        final active = world.createEntity(row);
        world
            .createEntity([..._car(), _Tyres(), _Driver(), _Fuel(), _Parked()]);
        world.createEntity(_car());
        world.flushEntityQueues();

        final visits = <int>[];
        void check(Entity id, List<Component> columns) {
          expect(id, active);
          visits.add(columns.length);
          for (var i = 0; i < columns.length; i++) {
            expect(columns[i], same(row[i]));
          }
        }

        const exclude = {_Parked};
        world
            .query4<Position, Velocity, _Engine, _Tyres>(exclude: exclude)
            .forEach((id, a, b, c, d) => check(id, [a, b, c, d]));
        world
            .group4<Position, Velocity, _Engine, _Tyres>(exclude: exclude)
            .forEach((id, a, b, c, d) => check(id, [a, b, c, d]));
        world
            .query5<Position, Velocity, _Engine, _Tyres, _Driver>(
                exclude: exclude)
            .forEach((id, a, b, c, d, e) => check(id, [a, b, c, d, e]));
        world
            .group5<Position, Velocity, _Engine, _Tyres, _Driver>(
                exclude: exclude)
            .forEach((id, a, b, c, d, e) => check(id, [a, b, c, d, e]));
        world
            .query6<Position, Velocity, _Engine, _Tyres, _Driver, _Fuel>(
                exclude: exclude)
            .forEach((id, a, b, c, d, e, f) => check(id, [a, b, c, d, e, f]));
        world
            .group6<Position, Velocity, _Engine, _Tyres, _Driver, _Fuel>(
                exclude: exclude)
            .forEach((id, a, b, c, d, e, f) => check(id, [a, b, c, d, e, f]));
        expect(visits, [4, 4, 5, 5, 6, 6]);
      });
    });
  }

  test('each exclusion set has independent live membership and contains', () {
    final world = _garage();
    final excluded = <Type>{_Parked};
    final moving = world.committedView({Position}, exclude: excluded);
    excluded.clear();
    final intact = world.viewForTypes({Position}, exclude: {_Wrecked});
    final all = world.committedView({Position});
    final a = world.createEntity([..._car(), _Parked()]);
    final b = world.createEntity([..._car(), _Wrecked()]);
    world.flushEntityQueues();
    expect(all, unorderedEquals([a, b]));
    expect(moving, [b]);
    expect(moving.contains(a), isFalse);
    expect(moving.contains(b), isTrue);
    expect(intact, [a]);
    world.removeComponents(a, [_Parked]);
    expect(moving.length, 2);
    expect(moving.contains(a), isTrue);
    expect(intact, [a]);
  });

  test('binding without autoFlush leaves pending creations untouched', () {
    final world = _garage();
    final id = world.createEntity(_car());
    final query = world.query3<Position, Velocity, _Engine>(autoFlush: false);
    final group = world.group3<Position, Velocity, _Engine>(autoFlush: false);
    expect(query.entities, isEmpty);
    expect(group.entities, isEmpty);
    expect(world.hasPendingChanges, isTrue);
    expect(world.query2<Position, Position>().entities, [id]);
    expect(query.entities, [id]);
    expect(group.entities, [id]);
    final visits = <Entity>[];
    world.query2<Position, Position>().forEach((id, a, b) {
      expect(a, same(b));
      visits.add(id);
    });
    expect(visits, [id]);
  });

  test('a following system sees edits and deletions before new spawns', () {
    const exclude = {_Parked};
    late Entity parked, deleted, spawned;
    final visits = <Entity>[];
    final world = _garage(systems: [
      _Step((world) {
        spawned = world.createEntity(_car());
        world.group2<Position, Velocity>(exclude: exclude).forEach((id, p, v) {
          visits.add(id);
          if (id == parked) world.addComponents(id, [_Parked()]);
          if (id == deleted) world.destroyEntity(id);
        });
        expect(world.query2<Position, Velocity>(exclude: exclude).entities,
            unorderedEquals([parked, deleted]));
      }),
      _Step((world) {
        expect(world.query2<Position, Velocity>(exclude: exclude).entities,
            isEmpty);
        expect(world.group2<Position, Velocity>(exclude: exclude).entities,
            isEmpty);
      }),
    ]);
    parked = world.createEntity(_car());
    deleted = world.createEntity(_car());
    world.process();
    expect(visits, unorderedEquals([parked, deleted]));
    expect(world.committedView({Position}), [parked]);
    expect(
        world.group2<Position, Velocity>(exclude: exclude).entities, [spawned]);
  });

  test('unknown and contradictory exclusions throw before iteration', () {
    final world = _garage();
    for (final exclude in [
      {Position},
      {OtherComponent65}
    ]) {
      expect(() => world.committedView({Position}, exclude: exclude),
          throwsArgumentError);
      expect(() => world.query2<Position, Velocity>(exclude: exclude),
          throwsArgumentError);
      expect(() => world.group3<_Engine, Position, Velocity>(exclude: exclude),
          throwsArgumentError);
    }
  });
}
