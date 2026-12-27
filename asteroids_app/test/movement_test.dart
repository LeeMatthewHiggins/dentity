import 'package:asteroids_app/basic_components.dart';
import 'package:dentity/dentity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('motion sees only live moving objects, including respawns', () {
    final world = World.create(
      components: [Position, Velocity],
      systems: [MovementSystem()],
    );
    final stationary = world.createEntity([Position(1, 2)]);
    final shot = world.createEntity([Position(3, 5), Velocity(2, 4)]);
    world.process();
    expect(world.getComponent<Position>(stationary), Position(1, 2));
    expect(world.getComponent<Position>(shot), Position(5, 9));
    world.destroyEntity(shot);
    world.flushEntityQueues();
    final next = world.createEntity([Position(0, 0), Velocity(-1, -2)]);
    world.process();
    expect(world.getComponent<Position>(next), Position(-1, -2));
  });
}
