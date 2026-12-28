import 'package:dentity/dentity.dart';

import 'packed_vectors.dart' show movementWorld, Move, Position, Velocity;

/// Fire two projectiles, then reuse the first row while the second flies on.
void main() {
  final move = Move();
  final world = movementWorld(move);

  final position = Position(0, 0);
  final velocity = Velocity(8, 0);
  final shots = world.entityBatch([
    [position, velocity],
    [Position(0, 0), Velocity(0, 4)],
  ]);
  const step = Duration(milliseconds: 250);
  shots.spawn();
  final firstShot = world.ref(shots[0]!);
  world.process(delta: step);
  if (move.moved != 2 || firstShot.read<Position>(world)?.x != 2) {
    throw StateError('Both shots should have moved');
  }

  // Deletion is queued. Wait for the flush before resetting the components.
  shots.destroy(end: 1);
  world.flushEntityQueues();
  position.x = 10;
  velocity.x = -4;
  shots.spawn(end: 1);
  world.process(delta: step);

  // A delayed hit on the old shot cannot target the new one.
  final replacement = world.getComponent<Position>(shots[0]!)!;
  final continuing = world.getComponent<Position>(shots[1]!)!;
  if (world.resolve(firstShot) != null ||
      !identical(replacement, position) ||
      replacement.x != 9 ||
      continuing.y != 2) {
    throw StateError('Unexpected projectile lifetime or position');
  }
  print('New shot at x=${replacement.x}, second shot at y=${continuing.y}');
}
