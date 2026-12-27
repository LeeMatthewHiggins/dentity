import 'package:tecs/tecs.dart';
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

class _Movement extends System<double> {
  final params = QueryParams([Position, Velocity]);
  int visits = 0;

  @override
  void update(double dt) {
    world.queryEach(params, (row) {
      final p = row.get<Position>();
      final v = row.get<Velocity>();
      p.x += v.x * dt;
      p.y += v.y * dt;
      visits++;
    });
  }
}

class _Tecs extends Peer<EntityID> {
  final world = World();
  final motion = _Movement();

  _Tecs() {
    world.addSystem(motion);
  }

  @override
  int get visits => motion.visits;

  @override
  int get entityCount => world.entityCount;

  @override
  EntityID createMarker() {
    final id = world.createEntity();
    world.instant.addComponent(id, Position(-1, 0));
    return id;
  }

  @override
  EntityID spawn(int slot, int birth) {
    final id = world.createEntity();
    world.instant.addComponents(id, [Position(slot, birth), Velocity(slot)]);
    return id;
  }

  @override
  void remove(List<EntityID> ids, int start, int end) =>
      world.instant.removeEntities(ids.getRange(start, end));

  @override
  void step() => world.update(stepSeconds);

  @override
  bool markerIntact(EntityID marker) {
    final p = world.getComponent<Position>(marker)!;
    return world.getComponent<Velocity>(marker) == null &&
        p.slot == -1 &&
        p.x == 0 &&
        p.y == 0;
  }

  @override
  void inspect(Inspect<EntityID> check) {
    world.queryEach(motion.params, (row) {
      final p = row.get<Position>();
      check(row.entity, p.slot, p.x, p.y);
    });
  }
}

void main(List<String> args) => run(args, 'tecs', _Tecs.new);
