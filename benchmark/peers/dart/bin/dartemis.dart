import 'package:dartemis/dartemis.dart';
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

class _Movement extends EntitySystem {
  _Movement() : super(Aspect(allOf: [Position, Velocity]));

  late final Mapper<Position> positions;
  late final Mapper<Velocity> velocities;
  late Iterable<Entity> members;
  int visits = 0;

  @override
  void initialize(World world) {
    super.initialize(world);
    positions = Mapper<Position>(world);
    velocities = Mapper<Velocity>(world);
  }

  @override
  void processEntities(Iterable<Entity> entities) {
    // Keep a reference to the ECS system view for post-step verification.
    members = entities;
    final dt = delta;
    for (final id in entities) {
      final p = positions[id];
      final v = velocities[id];
      p.x += v.x * dt;
      p.y += v.y * dt;
      visits++;
    }
  }
}

class _Dartemis extends Peer<Entity> {
  final world = World();
  final motion = _Movement();

  _Dartemis() {
    world
      ..addSystem(motion)
      ..initialize()
      ..delta = stepSeconds;
  }

  @override
  int get visits => motion.visits;

  @override
  int get entityCount => world.entityManager.activeEntityCount;

  @override
  Entity createMarker() => world.createEntity([Position(-1, 0)]);

  @override
  Entity spawn(int slot, int birth) =>
      world.createEntity([Position(slot, birth), Velocity(slot)]);

  @override
  void remove(List<Entity> ids, int start, int end) {
    for (var i = start; i < end; i++) {
      world.deleteEntity(ids[i]);
    }
    // Group -1 processes deferred deletions without running movement.
    world.process(-1);
  }

  @override
  void step() => world.process();

  @override
  bool markerIntact(Entity marker) {
    final p = motion.positions[marker];
    return world.entityManager.isActive(marker) &&
        !motion.velocities.has(marker) &&
        p.slot == -1 &&
        p.x == 0 &&
        p.y == 0;
  }

  @override
  void inspect(Inspect<Entity> check) {
    for (final id in motion.members) {
      final p = motion.positions[id];
      check(id, p.slot, p.x, p.y);
    }
  }
}

void main(List<String> args) => run(args, 'dartemis', _Dartemis.new);
