import 'dart:math';

import 'package:dentity/dentity.dart';
import 'package:test/test.dart';

import 'test_helpers.dart';

class _Flag<T> extends Component {
  @override
  _Flag<T> clone() => _Flag<T>();

  @override
  int compareTo(covariant _Flag<T> other) => 0;
}

void _five(void Function<T>() visit) {
  visit<int>();
  visit<String>();
  visit<double>();
  visit<bool>();
  visit<Uri>();
}

// 3 ordinary types and 125 flags put the last marker at bit 127.
World _wideWorld() {
  final types = <Type>[Position, Velocity, OtherComponent];
  _five(<A>() {
    _five(<B>() {
      _five(<C>() => types.add(_Flag<(A, B, C)>));
    });
  });
  return World.create(components: types);
}

// A four-bit test model is independent of the world's 128-bit mask layout.
List<Component> _components(int mask) => [
      if (mask & 1 != 0) Position(1, 2),
      if (mask & 2 != 0) Velocity(3, 4),
      if (mask & 4 != 0) OtherComponent(),
      if (mask & 8 != 0) _Flag<(Uri, Uri, Uri)>(),
    ];

Set<Type> _types(int mask) =>
    {for (final component in _components(mask)) component.runtimeType};

// Model the previous ordered map of ordered sets. Preserve empty buckets
// and the place of an entity whose components change without changing type.
class _OrderModel {
  final world = _wideWorld();
  final random = Random(8197);
  final masks = <Entity, int>{};
  final buckets = <int, Set<Entity>>{};
  final retired = <Entity>{};
  int reused = 0;

  late final views = {
    for (final filter in [0, 1, 2, 3, 4, 8, 9, 12, 15])
      filter: world.viewForTypes(_types(filter)),
  };

  void _move(Entity id, int next) {
    final old = masks[id];
    if (old == next) return;
    if (old != null) buckets[old]!.remove(id);
    masks[id] = next;
    (buckets[next] ??= <Entity>{}).add(id);
  }

  void spawn(int mask) {
    final id = world.createEntity(_components(mask));
    if (retired.remove(id)) reused++;
    expect(masks.containsKey(id), isFalse);
    world.flushEntityQueues();
    _move(id, mask);
  }

  void delete(Entity id) {
    world.destroyEntity(id);
    world.flushEntityQueues();
    buckets[masks.remove(id)]!.remove(id);
    retired.add(id);
    expect(world.getComponent<_Flag<(Uri, Uri, Uri)>>(id), isNull);
  }

  void change() {
    final action = random.nextInt(4);
    final mask = random.nextInt(16);
    if (masks.isEmpty || (action == 0 && masks.length < 40)) {
      spawn(mask);
      return;
    }
    final id = masks.keys.elementAt(random.nextInt(masks.length));
    if (action == 1) {
      delete(id);
    } else if (action == 2) {
      world.addComponents(id, _components(mask));
      _move(id, masks[id]! | mask);
    } else {
      world.removeComponents(id, _types(mask));
      _move(id, masks[id]! & ~mask);
    }
  }

  List<Entity> matching(int filter) => [
        for (final bucket in buckets.entries)
          if (bucket.key & filter == filter) ...bucket.value,
      ];

  void verify(int step) {
    expect(world.entityManager.entityCount, masks.length);
    expect(world.entityManager.entities.toList(), matching(0),
        reason: 'step $step');
    for (final entry in views.entries) {
      final expected = matching(entry.key);
      final reason = 'step $step, filter ${entry.key}';
      expect(entry.value.length, expected.length, reason: reason);
      expect(entry.value.toList(), expected, reason: reason);
    }
  }
}

class _ReversedMasks extends ArchetypeManagerBigInt {
  _ReversedMasks(super.types);

  @override
  Iterable<Type> getComponentTypes(Archetype archetype) =>
      super.getComponentTypes(archetype).toList().reversed;
}

class _ObservedStorage extends ComponentManager {
  final List<String> log;
  void Function(Entity)? onRemove;
  _ObservedStorage(this.log)
      : super(
          archetypeManagerFactory: _ReversedMasks.new,
          componentArrayFactories: {
            Velocity: SimpleSparseList<Velocity>.new,
            Position: SimpleSparseList<Position>.new,
            OtherComponent: SimpleSparseList<OtherComponent>.new,
          },
        );

  @override
  void onComponentWillRemove(Entity entity, Component component) {
    expect(getComponentByType(component.runtimeType, entity), same(component));
    log.add('remove ${component.runtimeType} $entity');
    onRemove?.call(entity);
    super.onComponentWillRemove(entity, component);
  }
}

class _Observer implements EntityManagerListener {
  final String label;
  final List<String> log;
  final EntityView positions;
  _Observer(this.label, this.log, this.positions);

  void _record(String event, Entity id) {
    log.add('$label $event $id ${positions.toList()}');
  }

  @override
  void onEntityCreated(Entity entity) => _record('create', entity);

  @override
  void onEntityWillDestroy(Entity entity) => _record('destroy', entity);

  @override
  void onEntityArchetypeChanged(Entity entity, Archetype next, Archetype old) =>
      _record('move', entity);
}

void main() {
  test(
      'cached views match insertion order across edits, empty buckets and reuse',
      () {
    final model = _OrderModel();
    model.verify(-1);
    for (var mask = 15; mask >= 0; mask--) {
      model.spawn(mask);
    }
    for (var step = 0; step < 600; step++) {
      model.change();
      model.verify(step);
    }
    for (final id in model.masks.keys.toList()) {
      model.delete(id);
    }
    model.verify(600);
    for (var mask = 0; mask < 16; mask++) {
      model.spawn(mask);
    }
    model.verify(601);
    expect(model.reused, greaterThan(50));
  });

  test('exhausted iterators stay exhausted across later changes', () {
    final world = _wideWorld();
    final positions = world.viewForTypes({Position});
    final empty = positions.iterator;
    expect(empty.moveNext(), isFalse);
    final first = world.createEntity(_components(1));
    world.flushEntityQueues();
    final single = positions.iterator;
    expect(single.moveNext(), isTrue);
    expect(single.current, first);
    expect(single.moveNext(), isFalse);
    expect(single.moveNext(), isFalse);
    world.createEntity(_components(1));
    world.createEntity(_components(3));
    world.flushEntityQueues();
    expect(positions.length, 3);
    expect(single.moveNext(), isFalse);
    expect(empty.moveNext(), isFalse);
    final many = positions.iterator;
    for (final id in positions) {
      expect(many.moveNext(), isTrue);
      expect(many.current, id);
    }
    expect(many.moveNext(), isFalse);
    world.createEntity(_components(9));
    world.flushEntityQueues();
    expect(positions.length, 4);
    expect(many.moveNext(), isFalse);
  });

  test('editing the current bucket invalidates an active iterator', () {
    final world = _wideWorld();
    final id = world.createEntity(_components(1));
    world.createEntity(_components(1));
    world.flushEntityQueues();
    final iterator = world.viewForTypes({Position}).iterator;
    expect(iterator.moveNext(), isTrue);
    world.addComponents(id, [Velocity(2, 1)]);
    expect(iterator.moveNext, throwsA(isA<ConcurrentModificationError>()));
  });

  test('a column callback cannot move the slot being unlinked', () {
    final log = <String>[];
    final storage = _ObservedStorage(log);
    final world = World(storage, EntityManager(storage), []);
    final positions = world.viewForTypes({Position});
    final first = world.createEntity(_components(1));
    final second = world.createEntity(_components(1));
    world.flushEntityQueues();
    storage.onRemove = (id) {
      expect(() => world.addComponents(id, [Velocity(1, 2)]), throwsStateError);
    };
    world.destroyEntity(first);
    world.flushEntityQueues();
    expect(log, ['remove $Position $first']);
    expect(positions.toList(), [second]);
    expect(world.createEntity(_components(1)), first);
    world.flushEntityQueues();
    expect(positions.toList(), [second, first]);
    expect(world.getComponent<Velocity>(first), isNull);
  });

  test('callbacks see committed moves and ordered removals before slot reuse',
      () {
    final log = <String>[];
    final storage = _ObservedStorage(log);
    final manager = EntityManager(storage);
    final world = World(storage, manager, []);
    final positions = world.viewForTypes({Position});
    manager.addObserver(_Observer('a', log, positions));
    manager.addObserver(_Observer('b', log, positions));
    final x = world.createEntity(_components(1));
    final y = world.createEntity(_components(3));
    world.flushEntityQueues();
    world.addComponents(x, [Velocity(2, 3)]);
    world.destroyEntity(y);
    world.destroyEntity(x);
    world.flushEntityQueues();
    expect(world.createEntity(_components(3)), y);
    world.flushEntityQueues();
    expect(log, [
      'a create $x [$x]',
      'b create $x [$x]',
      'a create $y [$x, $y]',
      'b create $y [$x, $y]',
      'a move $x [$y, $x]',
      'b move $x [$y, $x]',
      'a destroy $y [$y, $x]',
      'b destroy $y [$y, $x]',
      'remove $Velocity $y',
      'remove $Position $y',
      'a destroy $x [$x]',
      'b destroy $x [$x]',
      'remove $Velocity $x',
      'remove $Position $x',
      'a create $y [$y]',
      'b create $y [$y]',
    ]);
  });
}
