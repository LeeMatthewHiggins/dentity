import 'package:dentity/dentity.dart';
import 'package:test/test.dart';

import 'test_helpers.dart';

class _Rare extends SimpleSparseList<Velocity> {}

class _Narrow extends Position {
  _Narrow() : super(0, 0);
}

void main() {
  test('custom sparse and contiguous columns follow growth, edits and reuse',
      () {
    final world = (WorldBuilder()
          ..register<Position>()
          ..register<Velocity>(storage: _Rare.new))
        .build();
    final query = world.query2<Position, Velocity>();
    final positions = world.column<Position>();
    final speeds = world.column<Velocity>();
    for (var i = 0; i < 200; i++) {
      world.createEntity([Position(0, 0)]);
    }
    expect(positions.length, 0);
    world.flushEntityQueues();
    expect(positions.length, 200);
    expect(positions[999], isNull);
    world.addComponents(199, [Velocity(3, 4)]);
    query.forEach((id, p, v) => p.x += v.x);
    expect(positions[199]?.x, 3);
    expect(speeds.ids, [199]);
    expect(speeds.values.single.y, 4);
    expect(positions, isNot(isA<SparseList>()));
    world.destroyEntity(199);
    world.flushEntityQueues();
    expect(speeds.length, 0);
    expect(world.createEntity([Position(8, 9), Velocity(1, 2)]), 199);
    world.flushEntityQueues();
    query.forEach((id, p, v) => p.x += v.x);
    expect(positions[199]?.x, 9);
    expect(() => world.column<OtherComponent>(), throwsArgumentError);
  });

  test('invalid registrations fail before the first spawn', () {
    final builder = WorldBuilder()..register<Position>();
    expect(builder.register<Position>, throwsArgumentError);
    expect(builder.register<Component>, throwsArgumentError);
    expect(builder.register<Never>, throwsArgumentError);
    expect(() => World.create(components: [Velocity, Velocity]),
        throwsArgumentError);
    final bad = WorldBuilder()
      ..register<Position>(storage: SimpleSparseList<_Narrow>.new);
    expect(bad.build, throwsArgumentError);
    final column = SimpleSparseList<Velocity>();
    final shared = WorldBuilder()..register<Velocity>(storage: () => column);
    shared.build();
    expect(shared.build, throwsArgumentError);
    final used = WorldBuilder()
      ..register<Position>(
          storage: () => SimpleSparseList<Position>()..[0] = Position(0, 0));
    expect(used.build, throwsArgumentError);
  });
}
