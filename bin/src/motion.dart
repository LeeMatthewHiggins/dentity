part of 'scene.dart';

class Move extends Movement {
  late final movers = world.query2<Position, Velocity>();

  @override
  void move(double seconds) {
    movers.forEach((id, position, velocity) {
      position.x += velocity.x * seconds;
      position.y += velocity.y * seconds;
      visits++;
    });
  }
}

Map<String, Object> motion(int entities, int steps) {
  final move = Move();
  final world = World.create(
    components: [Position, Velocity],
    systems: [move],
    initialCapacity: entities + 1,
  );
  return simulate('motion', world, move, entities, steps);
}
