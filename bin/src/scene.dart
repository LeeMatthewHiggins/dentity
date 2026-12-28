import 'package:dentity/dentity.dart';

part 'motion.dart';
part 'packed.dart';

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

abstract class Movement extends System {
  int visits = 0;

  @override
  void process(Duration delta) {
    move(delta.inMicroseconds / Duration.microsecondsPerSecond);
  }

  void move(double seconds);
}

Map<String, Object> simulate(
  String template,
  World world,
  Movement movement,
  int entities,
  int steps,
) {
  // The beacon lacks velocity and must stay still.
  final positions = world.committedView({Position});
  final beacon = world.createEntity([Position(0, 0)]);
  for (var i = 0; i < entities; i++) {
    world.createEntity([Position(i.toDouble(), 0), Velocity(4, -2)]);
  }

  // The first step commits queued spawns before running the movement system.
  const delta = Duration(milliseconds: 250);
  for (var step = 0; step < steps; step++) {
    world.process(delta: delta);
  }
  final marker = world.getComponent<Position>(beacon)!;
  if (marker.x != 0 || marker.y != 0) throw StateError('The beacon moved');

  world.destroyEntity(beacon);
  world.flushEntityQueues();
  var sumX = 0.0;
  var sumY = 0.0;
  for (final id in positions) {
    final position = positions.getComponent<Position>(id)!;
    sumX += position.x;
    sumY += position.y;
  }
  return {
    'template': template,
    'entities': entities,
    'steps': world.frameCount,
    'stepMs': delta.inMilliseconds,
    'visits': movement.visits,
    'sumX': sumX,
    'sumY': sumY,
    'liveAfterCleanup': positions.length,
  };
}
