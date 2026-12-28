import 'package:dentity/dentity.dart';
import 'package:test/test.dart';

import 'test_helpers.dart';

World _scene() =>
    World.create(components: [Position, Velocity], enableStats: true);

class _Observer implements EntityManagerListener {
  final void Function(Entity)? created;
  final void Function(Entity)? deleting;
  _Observer({this.created, this.deleting});

  @override
  void onEntityCreated(Entity entity) => created?.call(entity);

  @override
  void onEntityWillDestroy(Entity entity) => deleting?.call(entity);

  @override
  void onEntityArchetypeChanged(Entity entity, Archetype next, Archetype old) {}
}

class _Storage extends ComponentManager {
  _Storage()
      : super(
          archetypeManagerFactory: ArchetypeManagerBigInt.new,
          componentArrayFactories: {Position: SimpleSparseList<Position>.new},
        );

  bool reject = false;
  void Function()? validate;
  final replacements = <(Component, Component)>[];

  @override
  void validateComponents(Entity entity, Iterable<Component> components) {
    validate?.call();
    if (reject) throw StateError('Preflight failed');
    super.validateComponents(entity, components);
  }

  @override
  void onComponentReplaced(Entity id, Component prior, Component next) {
    replacements.add((prior, next));
  }
}

void main() {
  test('batch reuse honors custom validation and duplicate writes', () {
    final storage = _Storage();
    final world = World(storage, EntityManager(storage), []);
    final first = Position(1, 0);
    final last = Position(2, 0);
    final batch = world.entityBatch([
      [first, last],
    ]);
    batch.spawn();
    world.flushEntityQueues();
    expect(storage.replacements, [(first, last)]);
    expect(world.getComponent<Position>(batch[0]!), same(last));
    batch.destroy();
    world.flushEntityQueues();
    storage.reject = true;
    expect(() => batch.spawn(), throwsStateError);
    expect(batch[0], isNull);
    expect(world.hasPendingChanges, isFalse);
    storage.reject = false;
    batch.spawn();
    world.flushEntityQueues();
    expect(storage.replacements, [(first, last), (first, last)]);
  });

  test('a validation callback cannot reserve the same slot twice', () {
    final storage = _Storage();
    final world = World(storage, EntityManager(storage), []);
    storage.validate = () {
      storage.validate = null;
      world.createEntity([]);
    };
    expect(() => world.createEntity([Position(0, 1)]), throwsStateError);
    expect(world.hasPendingChanges, isFalse);
    expect(world.hasFailed, isFalse);
    expect(world.createEntity([]), 0);
    world.flushEntityQueues();
    expect(world.entityManager.entities, [0]);
  });

  test('lazy edits that delete their target leave the world usable', () {
    final world = _scene();
    final id = world.createEntity([]);
    Iterable<T> afterRemoval<T>(T value) sync* {
      world.destroyEntity(id);
      world.flushEntityQueues();
      yield value;
    }

    expect(() => world.addComponents(id, afterRemoval(Position(0, 1))),
        throwsArgumentError);
    expect(world.createEntity([]), id);
    expect(() => world.removeComponents(id, afterRemoval(Position)),
        throwsArgumentError);
    expect(world.hasFailed, isFalse);
    expect(world.entityManager.entities, isEmpty);
  });

  test('cancel head, middle and tail before reusing slots in request order',
      () {
    final world = _scene();
    final manager = world.entityManager;
    final created = <Entity>[];
    manager.addObserver(_Observer(created: created.add));
    final ids = List.generate(
        7, (i) => world.createEntity([Position(i.toDouble(), 1)]));
    final cancelled = [ids[3], ids.last, ids.first];
    final refs = cancelled.map(world.ref).toList();
    for (final id in cancelled) {
      world.destroyEntity(id);
      world.destroyEntity(id);
    }
    expect(world.stats!.entities.deletionQueueSize, 3);
    manager.processDeletionQueue();
    expect(world.stats!.entities.creationQueueSize, 4);
    expect(world.stats!.entities.totalDestroyed, 0);
    for (final id in cancelled) {
      expect(world.createEntity([Position(8, 2)]), id);
    }
    final order = [ids[1], ids[2], ids[4], ids[5], ...cancelled];
    world.flushEntityQueues();
    expect(created, order);
    expect(manager.entities, order);
    expect(refs.map(world.resolve), everyElement(isNull));
    expect(world.stats!.entities.recycledCount, 3);
    expect(world.hasPendingChanges, isFalse);
  });

  test(
      'listener edits later spawns but appended clones wait for the next drain',
      () {
    final world = _scene();
    final first = world.createEntity([]);
    final batch = <Component>[Position(7, 1)];
    final last = world.createEntity(batch);
    batch.clear();
    late Entity clone;
    world.entityManager.addObserver(_Observer(created: (id) {
      if (id != first) return;
      world.addComponents(last, [Velocity(5, 6)]);
      clone = world.cloneEntity(last);
      world.removeComponents(last, [Velocity]);
    }));
    world.flushEntityQueues();
    expect(world.entityManager.entities, [first, last]);
    expect(world.stats!.entities.creationQueueSize, 1);
    expect(world.getComponent<Position>(last), Position(7, 1));
    expect(world.getComponent<Velocity>(last), isNull);
    expect(world.getComponent<Position>(clone), isNull);
    world.flushEntityQueues();
    expect(world.getComponent<Velocity>(clone), Velocity(5, 6));
    expect(world.getComponent<Position>(clone),
        isNot(same(world.getComponent<Position>(last))));
  });

  test(
      'a listener can reuse and cancel an earlier slot during a deletion drain',
      () {
    final world = _scene();
    final first = world.createEntity([]);
    final second = world.createEntity([]);
    world.flushEntityQueues();
    final firstRef = world.ref(first);
    final removed = <Entity>[];
    world.entityManager.addObserver(_Observer(deleting: (id) {
      removed.add(id);
      world.destroyEntity(id);
      if (id != second) return;
      final replacement = world.createEntity([]);
      expect(replacement, first);
      expect(world.resolve(firstRef), isNull);
      world.destroyEntity(replacement);
      world.destroyEntity(replacement);
    }));
    world.destroyEntity(first);
    world.destroyEntity(second);
    world.flushEntityQueues();
    expect(removed, [first, second]);
    expect(world.stats!.entities.creationQueueSize, 1);
    expect(world.stats!.entities.deletionQueueSize, 1);
    world.entityManager.processDeletionQueue();
    expect(world.hasPendingChanges, isFalse);
    expect(world.stats!.entities.totalDestroyed, 2);
    expect(world.entityManager.entities, isEmpty);
  });

  test('custom validation and replacement hooks run for recycled slots', () {
    final storage = _Storage();
    final world = World(storage, EntityManager(storage), []);
    final id = world.createEntity([Position(0, 1)]);
    world.flushEntityQueues();
    world.destroyEntity(id);
    world.flushEntityQueues();
    storage.reject = true;
    expect(() => world.createEntity([Position(2, 1)]), throwsStateError);
    expect(world.hasPendingChanges, isFalse);
    storage.reject = false;
    final previous = Position(3, 1);
    final current = Position(4, 1);
    expect(world.createEntity([previous]), id);
    world.flushEntityQueues();
    world.addComponents(id, [current]);
    expect(storage.replacements, [(previous, current)]);
    expect(world.getComponent<Position>(id), same(current));
  });
}
