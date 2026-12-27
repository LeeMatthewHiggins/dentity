import 'package:dentity/dentity.dart';
import 'package:test/test.dart';

import 'test_helpers.dart';

class _Step extends System {
  _Step(this.action);
  final void Function(World world) action;

  @override
  void process(Duration delta) => action(world);
}

class _Observer implements EntityManagerListener {
  _Observer(this.failAt);
  final String failAt;
  final events = <String>[];

  void record(String event) {
    events.add(event);
    if (event == failAt) throw StateError(event);
  }

  @override
  void onEntityCreated(Entity entity) => record('created');
  @override
  void onEntityWillDestroy(Entity entity) => record('destroy');
  @override
  void onEntityArchetypeChanged(Entity entity, Archetype next, Archetype old) =>
      record('changed');
}

World _world([List<System> systems = const []]) => World.create(
    components: [Position, Velocity], systems: systems, enableStats: true);

void _checkFailed(World world) {
  expect(world.hasFailed, isTrue);
  expect(world.isProcessing, isFalse);
  expect(world.frameCount, 0);
  expect(world.worldTime, Duration.zero);
  expect(world.stats!.frameCount, 0);
  expect(world.stats!.worldTime, Duration.zero);
  expect(world.process, throwsStateError);
  expect(world.flushEntityQueues, throwsStateError);
  expect(() => world.createEntity([]), throwsStateError);
  expect(() => world.destroyEntity(0), throwsStateError);
  expect(() => world.viewForTypes({}), throwsStateError);
  expect(world.entityManager.processDeletionQueue, throwsStateError);
  expect(world.entityManager.processCreationQueue, throwsStateError);
}

void main() {
  test('a failed step leaves writes visible but drops uncommitted edits', () {
    final world = _world([
      _Step((world) => world.addComponents(0, [Velocity(2, 3)])),
      _Step((world) {
        world.getComponent<Position>(0)!.x = 7;
        world.removeComponents(0, [Velocity]);
        world.createEntity([]);
        world.destroyEntity(0);
        throw StateError('stop');
      }),
    ]);
    world.createEntity([Position(0, 0)]);
    expect(world.process, throwsStateError);
    _checkFailed(world);
    expect(world.committedView({Velocity}), [0]);
    expect(world.getComponent<Position>(0)!.x, 7);
    expect(world.hasPendingChanges, isTrue);
    expect(world.stats!.entities.creationQueueSize, 1);
    expect(world.stats!.entities.deletionQueueSize, 1);
    expect(world.stats!.systems.single.callCount, 1);
    final reset = _world()..process();
    expect(reset.frameCount, 1);
    expect(reset.hasFailed, isFalse);
  });

  test('an observer interrupting ordered edits cannot be called twice', () {
    final observer = _Observer('changed');
    final world = _world([
      _Step((world) {
        world.addComponents(0, [Velocity(2, 3)]);
        world.removeComponents(0, [Position]);
      })
    ]);
    world.entityManager.addObserver(observer);
    world.createEntity([Position(0, 0)]);
    expect(world.process, throwsStateError);
    _checkFailed(world);
    expect(world.committedView({Position, Velocity}), [0]);
    expect(world.hasPendingChanges, isFalse);
    expect(observer.events, ['created', 'changed']);
  });

  test('a throwing creation callback stops an implicit drain', () {
    final world = _world();
    final observer = _Observer('created');
    world.entityManager.addObserver(observer);
    world.createEntity([]);
    world.createEntity([]);
    expect(() => world.viewForTypes({}), throwsStateError);
    _checkFailed(world);
    expect(world.committedView({}), [0]);
    expect(world.stats!.entities.totalCreated, 1);
    expect(world.stats!.entities.creationQueueSize, 1);
    expect(observer.events, ['created']);
  });

  test('destruction interrupted before removal keeps its pending request', () {
    final world = _world();
    final observer = _Observer('destroy');
    world.entityManager.addObserver(observer);
    world.createEntity([]);
    world.flushEntityQueues();
    world.destroyEntity(0);
    expect(world.flushEntityQueues, throwsStateError);
    _checkFailed(world);
    expect(world.committedView({}), [0]);
    expect(world.stats!.entities.totalDestroyed, 0);
    expect(world.stats!.entities.deletionQueueSize, 1);
    expect(observer.events, ['created', 'destroy']);
  });

  test('explicit membership boundary produces a deterministic replay', () {
    List<int> replay() {
      final world = _world();
      final moving = world.committedView({Position, Velocity});
      final trace = <int>[];
      for (var tick = 0; tick < 4; tick++) {
        world.createEntity([Position(0, 0), Velocity(1, 0)]);
        expect(moving, isEmpty);
        world.flushEntityQueues();
        world.edit(() {
          for (final id in moving) {
            trace.add(id);
            world.removeComponents(id, [Velocity]);
            world.addComponents(id, [Velocity(0, 1)]);
            world.removeComponents(id, [Velocity]);
          }
          expect(moving.length, 1);
        });
        expect(moving, isEmpty);
      }
      return trace;
    }

    expect(replay(), [0, 1, 2, 3]);
    expect(replay(), replay());
  });
}
