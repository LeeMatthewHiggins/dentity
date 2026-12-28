import 'package:dentity/dentity.dart';

class Hull extends Component {
  Hull(this.hp);
  int hp;

  @override
  Hull clone() => Hull(hp);

  @override
  int compareTo(covariant Hull other) => hp.compareTo(other.hp);
}

class Armour extends Component {
  Armour(this.rating);
  final int rating;

  @override
  Armour clone() => Armour(rating);

  @override
  int compareTo(covariant Armour other) => rating.compareTo(other.rating);
}

class Hit extends Component {
  Hit(this.power);
  final int power;

  @override
  Hit clone() => Hit(power);

  @override
  int compareTo(covariant Hit other) => power.compareTo(other.power);
}

class Invulnerable extends Component {
  @override
  Invulnerable clone() => Invulnerable();

  @override
  int compareTo(covariant Invulnerable other) => 0;
}

void main() {
  final world = (WorldBuilder()
        ..register<Hull>()
        ..register<Hit>()
        ..register<Armour>()
        ..register<Invulnerable>())
      .build();
  final ship = world.createEntity([Hull(100), Hit(20), Armour(5)]);
  final scout =
      world.createEntity([Hull(100), Hit(20), Armour(5), Invulnerable()]);
  world.flushEntityQueues();

  final hits = world.query3<Hull, Hit, Armour>(
    exclude: {Invulnerable},
    autoFlush: false,
  );
  final changes = world.trackChanges<Hull>();
  try {
    void step(List<int> expected) {
      hits.forEach((id, hull, hit, armour) {
        final damage = hit.power - armour.rating;
        if (damage > 0) {
          hull.hp -= damage;
          world.markChanged<Hull>(id);
        }
      });
      final updates =
          changes.drain().map((ref) => ref.read<Hull>(world)?.hp).toList();
      if (updates.join(',') != expected.join(',')) {
        throw StateError('Wrong health updates $updates');
      }
      print('Refresh health bars $updates');
    }

    step([85]); // Only the first ship took damage.
    world.removeComponents(scout, [Invulnerable]);
    step([70, 85]); // The bound query now includes both.
    world.patch<Hull>(ship, (hull) => hull.hp += 10);
    world.destroyEntity(scout);
    world.flushEntityQueues();
    final last = changes.drain().toList();
    if (last.length != 2 ||
        last.first.read<Hull>(world)?.hp != 80 ||
        last.last.read<Hull>(world) != null) {
      throw StateError('Expected a repair and a removal');
    }
  } finally {
    changes.dispose();
  }
}
