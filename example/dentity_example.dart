import 'dart:convert';

import 'package:dentity/dentity.dart';

class Position extends Component {
  Position(this.x);
  double x;

  @override
  Position clone() => Position(x);

  @override
  int compareTo(covariant Position other) => x.compareTo(other.x);
}

class Velocity extends Component {
  Velocity(this.dx);
  final double dx;

  @override
  Velocity clone() => Velocity(dx);

  @override
  int compareTo(covariant Velocity other) => dx.compareTo(other.dx);
}

class Move extends System {
  late final movers = world.query2<Position, Velocity>();

  @override
  void process(Duration delta) {
    final seconds = delta.inMicroseconds / Duration.microsecondsPerSecond;
    movers.forEach((id, p, v) => p.x += v.dx * seconds);
  }
}

class SavePosition extends ComponentSerializer<Position> {
  @override
  bool canSerialize(Object component) => component is Position;

  @override
  Map<String, Object> serialize(Position component) =>
      {'_type': 'position', 'x': component.x};

  @override
  bool canDeserialize(Object data) =>
      data is Map && data['_type'] == 'position' && data['x'] is num;

  @override
  Position deserialize(Object data) =>
      Position(((data as Map)['x'] as num).toDouble());
}

void main() {
  final world = World.create(
    components: [Position, Velocity],
    systems: [Move()],
    enableStats: true,
  );
  final id = world.createEntity([Position(2), Velocity(12)]);
  world.process(delta: const Duration(milliseconds: 250));
  final x = world.getComponent<Position>(id)!.x;
  if (x != 5) throw StateError('Incorrect movement');
  print('Position after 250 ms is $x');

  // Save position only. Omit transient components such as current velocity.
  final codec = WorldSerialiserJson(
    world,
    EntitySerialiserJson(world.entityManager, {Position: SavePosition()}),
  );
  final saved = jsonEncode(codec.serialize());
  world.destroyEntity(id);
  world.flushEntityQueues();

  final restored = codec.deserialize(jsonDecode(saved) as Object).single;
  world.flushEntityQueues();
  if (world.getComponent<Position>(restored)!.x != x ||
      world.getComponent<Velocity>(restored) != null) {
    throw StateError('Unexpected snapshot contents');
  }
  print(saved);
}
