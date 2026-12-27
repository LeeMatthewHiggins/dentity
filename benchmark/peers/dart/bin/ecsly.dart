import 'package:ecsly/ecsly.dart';
import 'package:dentity_dart_peers/driver.dart';

class Position extends Component {
  Position(this.slot, int birth) : x = birth.toDouble(), y = -birth.toDouble();

  final int slot;
  double x;
  double y;
}

class Velocity extends Component {
  Velocity(int slot)
    : x = (slot % 53 + 1).toDouble(),
      y = (slot % 31 - 16).toDouble();

  final double x;
  final double y;
}

class _Ecsly extends Peer<Entity> {
  final world = World();
  late final ComponentQuery movers;

  _Ecsly() {
    world.components
      ..registerObjectComponent<Position>()
      ..registerObjectComponent<Velocity>();
    movers = world.prepareQuery2<Position, Velocity>();
    world.createSchedule(ScheduleId.update).add(_move);
  }

  @override
  int visits = 0;

  @override
  int get entityCount => world.entities.count;

  @override
  Entity createMarker() => world.spawnComponents([Position(-1, 0)]);

  @override
  Entity spawn(int slot, int birth) =>
      world.spawnComponents([Position(slot, birth), Velocity(slot)]);

  @override
  void flush() => world.flush();

  @override
  void remove(List<Entity> ids, int start, int end) {
    for (var i = start; i < end; i++) {
      world.despawnEntity(ids[i]);
    }
    flush();
  }

  @override
  void step() {
    world.runSchedule(ScheduleId.update);
  }

  void _move(World world) {
    for (final chunk
        in movers.iterRaw2<Position, Position, Velocity, Velocity>()) {
      for (var i = 0; i < chunk.rowCount; i++) {
        final p = chunk.column1[i];
        final v = chunk.column2[i];
        p.x += v.x * stepSeconds;
        p.y += v.y * stepSeconds;
        visits++;
      }
    }
  }

  @override
  bool markerIntact(Entity marker) {
    final (entity, alive) = world.getEntity(marker);
    final p = entity.get<Position>()!;
    return alive &&
        !entity.has<Velocity>() &&
        p.slot == -1 &&
        p.x == 0 &&
        p.y == 0;
  }

  @override
  void inspect(Inspect<Entity> check) {
    for (final (entity, p, _) in world.queryMut2<Position, Velocity>()) {
      check(entity.entity, p.slot, p.x, p.y);
    }
  }
}

void main(List<String> args) => run(args, 'ecsly', _Ecsly.new);
