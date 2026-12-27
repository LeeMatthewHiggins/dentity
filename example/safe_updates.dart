import 'package:dentity/dentity.dart';

import 'dentity_example.dart' show Position, Velocity;

/// A delayed event can outlive a ship, or even the whole scene.
void main() {
  final builder = WorldBuilder()
    ..register<Position>()
    ..register<Velocity>(storage: SimpleSparseList<Velocity>.new);
  var scene = builder.build();
  final positions = scene.column<Position>();
  final moving = scene.committedView({Position, Velocity});

  final ship = scene.createEntity([Position(0), Velocity(8)]);
  final target = scene.ref(ship);
  void onHit() {
    final position = target.read<Position>(scene);
    if (position == null) return;
    position.x -= 1;
  }

  // Reading the column and view never commits a spawn.
  if (moving.isNotEmpty || positions[ship] != null) {
    throw StateError('Spawn became visible before the flush');
  }
  scene.flushEntityQueues();
  onHit();
  if (positions[ship]!.x != -1) throw StateError('Expected a hit');

  // Membership stays stable through this loop. Fields change immediately.
  scene.edit(() {
    for (final id in moving) {
      positions[id]!.x += 2;
      scene.removeComponents(id, [Velocity]);
    }
  });
  if (moving.isNotEmpty) throw StateError('Expected the ship to stop');

  target.destroy(scene);
  scene.flushEntityQueues();
  final replacement = scene.createEntity([Position(42)]);
  scene.flushEntityQueues();
  onHit();
  if (replacement != ship || positions[replacement]!.x != 42) {
    throw StateError('A delayed hit affected the new ship');
  }

  scene = builder.build();
  scene.createEntity([Position(100)]);
  scene.flushEntityQueues();
  onHit();
  if (scene.column<Position>()[0]!.x != 100) {
    throw StateError('A hit crossed a scene reset');
  }
  print('Only the original ship took the hit.');
}
