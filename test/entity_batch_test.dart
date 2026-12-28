import 'package:dentity/dentity.dart';
import 'package:test/test.dart';

import 'test_helpers.dart';

World _scene() =>
    World.create(components: [Position, Velocity], enableStats: true);

class _Point extends Vector2Component {
  _Point(super.x, super.y);

  @override
  _Point clone() => _Point(x, y);
}

class _Listener implements EntityManagerListener {
  _Listener(this.onCreate, this.onDelete);

  final void Function(Entity) onCreate;
  final void Function(Entity) onDelete;

  @override
  void onEntityCreated(Entity entity) => onCreate(entity);

  @override
  void onEntityWillDestroy(Entity entity) => onDelete(entity);

  @override
  void onEntityArchetypeChanged(Entity entity, Archetype next, Archetype old) {}
}

void main() {
  test('mixed layouts survive growth, reordered writes and recycled IDs', () {
    final world = _scene();
    final points = List.generate(131, (i) => Position(i.toDouble(), 0));
    final batch = world.entityBatch([
      for (var i = 0; i < points.length; i++)
        if (i.isEven)
          [points[i]]
        else
          [Velocity(i.toDouble(), 1), Position(-1, 0), points[i]],
    ]);
    final moving = world.committedView({Position, Velocity});
    for (var cycle = 0; cycle < 3; cycle++) {
      batch.spawn();
      expect(moving, isEmpty);
      world.flushEntityQueues();
      expect(moving.length, 65);
      for (var i = 0; i < points.length; i++) {
        expect(world.getComponent<Position>(batch[i]!), same(points[i]));
        expect(world.getComponent<Velocity>(batch[i]!)?.x,
            i.isEven ? isNull : equals(i.toDouble()));
      }
      batch.destroy(start: 65);
      batch.destroy();
      world.flushEntityQueues();
      expect(world.entityManager.entityCount, 0);
      expect(
          List.generate(batch.length, (i) => batch[i]), everyElement(isNull));
    }
  });

  test('rows are released on deletion, including within a listener drain', () {
    final world = _scene();
    final pool = world.entityBatch([[], []])..spawn();
    world.flushEntityQueues();
    final first = pool[0]!;
    final other = pool[1]!;
    final old = world.ref(first);
    world.entityManager.addObserver(_Listener((_) {}, (id) {
      if (id != other) return;
      expect(pool[0], isNull);
      pool.spawn(end: 1);
      expect(pool[0], first);
      expect(world.resolve(old), isNull);
    }));
    pool.destroy();
    world.flushEntityQueues();
    expect(pool[1], isNull);
    expect(world.entityManager.entityCount, 0);
    world.flushEntityQueues();
    expect(world.entityManager.entities, [first]);
    expect(world.resolve(old), isNull);
  });

  test('snapshot both levels of input once and retain the components', () {
    final world = _scene();
    final p = Position(1, 2);
    final row = <Component>[p];
    final rows = [row];
    var reads = 0;
    final batch = world.entityBatch(rows.map((values) => values.map((c) {
          reads++;
          return c;
        })));
    row.clear();
    rows.clear();
    expect(batch.length, 1);
    expect(batch[0], isNull);
    for (var i = 0; i < 2; i++) {
      p.x = i.toDouble();
      batch.spawn();
      final id = batch[0]!;
      expect(world.getComponent<Position>(id), isNull);
      expect(() => batch.spawn(), throwsStateError);
      world.flushEntityQueues();
      expect(world.getComponent<Position>(id), same(p));
      expect(() => batch.spawn(), throwsStateError);
      batch.destroy();
      expect(batch[0], id);
      expect(() => batch.spawn(), throwsStateError);
      world.flushEntityQueues();
      expect(batch[0], isNull);
    }
    expect(reads, 1);
  });

  test('invalid ranges fail before queueing and empty ranges do nothing', () {
    final world = _scene();
    final batch = world.entityBatch([[], []]);
    for (final (start, end) in [(-1, 1), (1, 0), (0, 3), (3, 3)]) {
      expect(() => batch.spawn(start: start, end: end), throwsRangeError);
      expect(() => batch.destroy(start: start, end: end), throwsRangeError);
    }
    batch.spawn(start: 2);
    batch.destroy(end: 0);
    final empty = world.entityBatch([]);
    empty.spawn();
    empty.destroy();
    expect(world.hasPendingChanges, isFalse);
    expect(() => batch[-1], throwsRangeError);
    expect(() => batch[2], throwsRangeError);
  });

  test('ranges and single commands share queue order and gauges', () {
    final world = _scene();
    final stats = world.stats!.entities;
    final batch = world.entityBatch(List.generate(4, (i) => [Position(0, 0)]));
    batch.spawn(start: 1, end: 3);
    final other = world.createEntity([Position(1, 0)]);
    batch.spawn(end: 1);
    expect(batch[3], isNull);
    expect(stats.creationQueueSize, 4);
    final view = world.committedView({Position});
    expect(view, isEmpty);
    world.flushEntityQueues();
    expect(view, [batch[1], batch[2], other, batch[0]]);
    batch.destroy(start: 1, end: 3);
    batch.destroy(start: 1, end: 3);
    expect(stats.deletionQueueSize, 2);
    world.flushEntityQueues();
    expect(view, [other, batch[0]]);
    expect(stats.totalDestroyed, 2);
    expect(stats.activeCount, 2);
    batch.spawn(start: 1);
    world.flushEntityQueues();
    expect(view, [other, batch[0], batch[1], batch[2], batch[3]]);
    expect(stats.recycledCount, 2);
  });

  test('pending edits and cancellation leave the original row reusable', () {
    final world = _scene();
    final original = Position(1, 2);
    final batch = world.entityBatch([
      [original],
    ]);
    batch.spawn();
    final pending = world.ref(batch[0]!);
    pending.add(world, [Velocity(5, 6)]);
    pending.remove(world, [Position]);
    final clone = world.cloneEntity(batch[0]!);
    batch.destroy();
    world.entityManager.processDeletionQueue();
    expect(batch[0], isNull);
    expect(world.stats!.entities.totalDestroyed, 0);
    batch.spawn();
    world.flushEntityQueues();
    expect(world.getComponent<Position>(clone), isNull);
    expect(world.getComponent<Velocity>(clone), Velocity(5, 6));
    expect(world.getComponent<Position>(batch[0]!), same(original));
    expect(world.getComponent<Velocity>(batch[0]!), isNull);
    expect(world.resolve(pending), isNull);
    expect(() => pending.destroy(world), throwsStateError);
  });

  test('an externally deleted row cannot destroy the next occupant', () {
    final world = _scene();
    final batch = world.entityBatch([
      [Position(1, 2)],
    ])
      ..spawn();
    world.flushEntityQueues();
    final id = batch[0]!;
    final old = world.ref(id);
    old.destroy(world);
    world.flushEntityQueues();
    expect(batch[0], isNull);
    expect(world.createEntity([Position(7, 8)]), id);
    world.flushEntityQueues();
    batch.destroy();
    expect(world.hasPendingChanges, isFalse);
    expect(world.getComponent<Position>(id), Position(7, 8));
    expect(() => old.destroy(world), throwsStateError);
  });

  test('fixed capacity keeps the accepted prefix and detaches packed data', () {
    final builder = WorldBuilder()
      ..register<_Point>(
        storage: () =>
            PackedVector2List<_Point>(preallocateSize: 1, growStep: 0),
      );
    final world = builder.build();
    final first = _Point(1, 2);
    final second = _Point(5, 6);
    final batch = world.entityBatch([
      [first],
      [second],
    ]);
    expect(() => batch.spawn(), throwsStateError);
    expect(batch[0], 0);
    expect(batch[1], isNull);
    expect(world.hasFailed, isFalse);
    world.flushEntityQueues();
    world.getComponent<_Point>(0)!.x = 100;
    batch.destroy();
    world.flushEntityQueues();
    batch.spawn(start: 1);
    world.flushEntityQueues();
    expect(batch[1], 0);
    expect(first.x, 100);
    first.x = 17;
    expect(world.getComponent<_Point>(0)!.x, 5);
    batch.destroy();
    world.flushEntityQueues();
    batch.spawn(end: 1);
    world.flushEntityQueues();
    expect(world.getComponent<_Point>(0), same(first));
    expect(first.x, 17);
  });

  test('listeners can append a range and edit a later reserved row', () {
    final world = _scene();
    final batch = world.entityBatch([[], [], []]);
    final created = <Entity>[];
    final removed = <Entity>[];
    world.entityManager.addObserver(_Listener((id) {
      created.add(id);
      if (id == batch[0]) {
        world.addComponents(batch[1]!, [Position(1, 2)]);
        batch.spawn(start: 2);
      }
    }, (id) {
      removed.add(id);
      if (id == batch[0]) {
        expect(batch[0], id);
        batch.destroy(start: 2);
      }
    }));
    batch.spawn(end: 2);
    world.flushEntityQueues();
    final ids = List.generate(3, (i) => batch[i]!);
    expect(created, ids.take(2));
    expect(world.getComponent<Position>(ids[1]), Position(1, 2));
    expect(world.stats!.entities.creationQueueSize, 1);
    world.flushEntityQueues();
    expect(created, ids);
    batch.destroy(end: 2);
    world.flushEntityQueues();
    expect(removed, ids.take(2));
    expect(world.stats!.entities.deletionQueueSize, 1);
    world.flushEntityQueues();
    expect(removed, ids);
    expect(world.hasPendingChanges, isFalse);
  });
}
