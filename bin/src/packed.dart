part of 'scene.dart';

class MovePacked extends Movement {
  late final movers = world.packedQuery2<Position, Velocity>();

  @override
  void move(double seconds) {
    visits += movers.addScaled(seconds);
  }
}

Map<String, Object> packed(int entities, int steps) {
  final move = MovePacked();
  final builder = WorldBuilder()
    ..register<Position>(
      storage: () => PackedVector2List<Position>(preallocateSize: entities + 1),
    )
    ..register<Velocity>(
      storage: () => PackedVector2List<Velocity>(preallocateSize: entities + 1),
    );
  final world = builder.build(systems: [move]);
  return simulate('packed', world, move, entities, steps);
}
