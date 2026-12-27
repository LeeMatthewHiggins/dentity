import 'package:dentity/dentity.dart';
import 'package:test/test.dart';

import 'test_helpers.dart';

World _scene() => World.create(components: [Position, Velocity]);

void main() {
  test('pending tokens become readable on commit and outlive membership edits',
      () {
    final world = _scene();
    final id = world.createEntity([]);
    final ref = world.ref(id);
    expect(world.resolve(ref), isNull);
    ref.add(world, [Position(2, 3)]);
    expect(ref.read<Position>(world), isNull);
    world.flushEntityQueues();
    expect(world.resolve(ref), id);
    expect(world.ref(id), same(ref));
    expect(ref.read<Position>(world)?.y, 3);
    ref.remove(world, [Position]);
    expect(world.resolve(ref), id);
    expect(ref.read<Position>(world), isNull);
    expect(() => world.ref(-1), throwsArgumentError);
  });

  for (final sameType in [false, true]) {
    test('delayed callback cannot touch reused slot, same shape $sameType', () {
      final world = _scene();
      final id = world.createEntity([Position(1, 1)]);
      world.flushEntityQueues();
      final old = world.ref(id);
      void delayed() => old.destroy(world);
      old.destroy(world);
      expect(world.resolve(old), id);
      world.flushEntityQueues();
      expect(
          world
              .createEntity([if (sameType) Position(4, 4) else Velocity(1, 0)]),
          id);
      world.flushEntityQueues();
      expect(world.resolve(old), isNull);
      expect(old.read<Position>(world), isNull);
      expect(() => old.add(world, [Position(9, 9)]), throwsStateError);
      expect(() => old.remove(world, [Velocity]), throwsStateError);
      expect(delayed, throwsStateError);
      expect(world.hasPendingChanges, isFalse);
      expect(world.ref(id), isNot(same(old)));
    });
  }

  test('cancelled spawns and reset worlds never revive an old token', () {
    final world = _scene();
    final ref = world.ref(world.createEntity([]));
    ref.destroy(world);
    world.entityManager.processDeletionQueue();
    for (final scene in [world, _scene()]) {
      final current = scene.ref(scene.createEntity([]));
      scene.process();
      expect(scene.resolve(current), 0);
      expect(scene.resolve(ref), isNull);
      expect(() => ref.destroy(scene), throwsStateError);
    }
    final other = _scene();
    other.createEntity([]);
    other.process();
    expect(other.resolve(world.ref(0)), isNull);
    expect(() => world.ref(0).destroy(other), throwsStateError);
  });

  test('materializing a lazy edit cannot smuggle a replacement past validation',
      () {
    final world = _scene();
    final ref = world.ref(world.createEntity([]));
    world.process();
    Iterable<Component> batch() sync* {
      ref.destroy(world);
      world.flushEntityQueues();
      world.createEntity([]);
      world.process();
      yield Position(2, 3);
    }

    expect(() => ref.add(world, batch()), throwsStateError);
    expect(world.getComponent<Position>(0), isNull);
  });
}
