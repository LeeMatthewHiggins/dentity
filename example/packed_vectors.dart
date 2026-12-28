import 'package:dentity/dentity.dart';

class Position extends Vector2Component {
  Position(super.x, super.y);

  @override
  Position clone() => Position(x, y);
}

class Velocity extends Vector2Component {
  Velocity(super.x, super.y);

  @override
  Velocity clone() => Velocity(x, y);
}

class Move extends System {
  late final movers = world.packedQuery2<Position, Velocity>();
  int moved = 0;

  @override
  void process(Duration delta) {
    final seconds = delta.inMicroseconds / Duration.microsecondsPerSecond;
    moved = movers.addScaled(seconds);
  }
}

World movementWorld(Move move) => (WorldBuilder()
      ..register<Position>(storage: PackedVector2List<Position>.new)
      ..register<Velocity>(storage: PackedVector2List<Velocity>.new))
    .build(systems: [move]);

void main() {
  final move = Move();
  final world = movementWorld(move);

  final position = Position(10, 5);
  final ship = world.createEntity([position, Velocity(4, -2)]);
  final beacon = world.createEntity([Position(3, 7)]);
  world.process(delta: const Duration(milliseconds: 500));

  if (move.moved != 1 ||
      position.x != 12 ||
      position.y != 4 ||
      world.getComponent<Position>(beacon)!.x != 3) {
    throw StateError('Only the ship should move');
  }
  print('Ship at (${position.x}, ${position.y})');

  // Ordinary component access still reads and writes the packed data.
  world.getComponent<Velocity>(ship)!.x = -8;
  world.process(delta: const Duration(milliseconds: 250));
  if (position.x != 10 || position.y != 3.5) {
    throw StateError('Velocity change was lost');
  }
  print('Ship after reversing at (${position.x}, ${position.y})');
}
