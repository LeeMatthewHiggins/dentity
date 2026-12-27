import 'dart:math';

import 'package:dentity/dentity.dart';
import 'package:test/test.dart';

import 'test_helpers.dart';

class _Listener implements EntityManagerListener {
  _Listener(this.onSpawn);
  final void Function() onSpawn;

  @override
  void onEntityCreated(Entity entity) => onSpawn();

  @override
  void onEntityWillDestroy(Entity entity) {}

  @override
  void onEntityArchetypeChanged(
      Entity entity, Archetype next, Archetype previous) {}
}

class _EvenManager extends EntityManager {
  _EvenManager(super.manager);

  @override
  EntityView getOrCreateView(Archetype archetype) => _EvenView(this, archetype);
}

class _EvenView extends EntityView {
  _EvenView(super.manager, super.archetype);

  Iterable<Entity> get _visible sync* {
    final ids = super.iterator;
    while (ids.moveNext()) {
      if (ids.current.isEven) yield ids.current;
    }
  }

  @override
  Iterator<Entity> get iterator => _visible.iterator;

  @override
  int get length => _visible.length;

  @override
  bool contains(Object? element) => _visible.contains(element);
}

void main() {
  test(
      'overlapping dense groups stay aligned after swap removal, growth and release',
      () {
    final world = (WorldBuilder()
          ..register<Position>()
          ..register<Velocity>()
          ..register<OtherComponent>(
              storage: SimpleSparseList<OtherComponent>.new))
        .build();
    final moving = world.group2<Position, Velocity>();
    final flagged = world.group3<Velocity, OtherComponent, Position>();
    final plain = world.group2<Velocity, Position>(exclude: {OtherComponent});
    final random = Random(3907);
    final live = <Entity>[];
    void spawn() {
      live.add(world.createEntity([
        Position(random.nextDouble(), 0),
        Velocity(random.nextDouble(), 0),
        if (random.nextBool()) OtherComponent(),
      ]));
    }

    void check() {
      final ids =
          live.where((id) => world.getComponent<Velocity>(id) != null).toSet();
      final marked = ids
          .where((id) => world.getComponent<OtherComponent>(id) != null)
          .toSet();
      final unmarked = ids.difference(marked);
      void verify(Set<Entity> expected, Entity id, Position p, Velocity v) {
        expect(expected.remove(id), isTrue,
            reason: 'Unexpected or repeated ID $id');
        expect(p, same(world.getComponent<Position>(id)));
        expect(v, same(world.getComponent<Velocity>(id)));
      }

      moving.forEach((id, p, v) => verify(ids, id, p, v));
      flagged.forEach((id, v, flag, p) {
        verify(marked, id, p, v);
        expect(flag, same(world.getComponent<OtherComponent>(id)));
      });
      plain.forEach((id, v, p) => verify(unmarked, id, p, v));
      expect(ids, isEmpty);
      expect(marked, isEmpty);
      expect(unmarked, isEmpty);
    }

    void change() {
      final index = random.nextInt(live.length);
      final id = live[index];
      switch (random.nextInt(6)) {
        case 0:
          world.destroyEntity(live.removeAt(index));
          world.flushEntityQueues();
          spawn();
          world.flushEntityQueues();
        case 1:
          world.addComponents(id, [Velocity(random.nextDouble(), 0)]);
        case 2:
          world.removeComponents(id, [Velocity]);
        case 3:
          world.addComponents(id, [OtherComponent()]);
        case 4:
          world.removeComponents(id, [OtherComponent]);
        case 5:
          world.addComponents(id, [Position(random.nextDouble(), 0)]);
      }
    }

    spawn();
    world.flushEntityQueues();
    check();
    for (var i = 0; i < 150; i++) {
      spawn();
    }
    world.flushEntityQueues();
    check();
    for (var round = 0; round < 20; round++) {
      for (var i = 0; i < 30; i++) {
        change();
      }
      check();
      if (round.isEven) world.releaseGroupStorage();
    }
    world.edit(() => expect(world.releaseGroupStorage, throwsStateError));
    check();
  });

  test('creation callbacks cannot change exclusions for a cached view', () {
    final world = World.create(components: [Position, OtherComponent]);
    final exclude = <Type>{OtherComponent};
    world.entityManager.addObserver(_Listener(exclude.clear));
    world.createEntity([Position(0, 0), OtherComponent()]);
    final filtered = world.viewForTypes({Position}, exclude: exclude);
    expect(exclude, isEmpty);
    expect(filtered, isEmpty);
    expect(world.committedView({Position}, exclude: {OtherComponent}), isEmpty);
  });

  test('custom view restrictions apply to ordered and dense callbacks', () {
    final storage = ComponentManager(
      componentArrayFactories: {
        Position: () => SimpleSparseList<Position>(),
        Velocity: () => SimpleSparseList<Velocity>(),
        OtherComponent: () => SimpleSparseList<OtherComponent>(),
      },
      archetypeManagerFactory: ArchetypeManagerBigInt.new,
    );
    final world = World(storage, _EvenManager(storage), []);
    for (var i = 0; i < 4; i++) {
      world.createEntity(
          [Position(0, 0), Velocity(0, 0), if (i == 2) OtherComponent()]);
    }
    final visits = <Entity>[];
    void visit(Entity id, Position p, Velocity v) => visits.add(id);
    world.query2<Position, Velocity>().forEach(visit);
    expect(visits, unorderedEquals([0, 2]));
    visits.clear();
    world.group2<Position, Velocity>().forEach(visit);
    expect(visits, unorderedEquals([0, 2]));
    visits.clear();
    world.group2<Position, Velocity>(exclude: {OtherComponent}).forEach(visit);
    expect(visits, [0]);
  });
}
