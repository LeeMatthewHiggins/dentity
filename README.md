# Dentity

An entity component system for Dart and Flutter with no runtime dependencies. Store data in components, find matching entities with typed queries and run systems in a predictable order.

**[Run the Dart examples](https://leematthewhiggins.github.io/dentity/examples/)** · [pub.dev](https://pub.dev/packages/dentity) · [API reference](https://pub.dev/documentation/dentity/latest/) · [CLI](https://github.com/LeeMatthewHiggins/dentity/blob/main/docs/cli.md) · [Agent skill](https://github.com/LeeMatthewHiggins/dentity/blob/main/skills/dentity/SKILL.md)

| [Play Asteroids](https://leematthewhiggins.github.io/dentity/asteroids/) | [Run the profiler](https://leematthewhiggins.github.io/dentity/benchmark/) |
| --- | --- |
| [![Ship and moving asteroids with a shield meter](https://raw.githubusercontent.com/LeeMatthewHiggins/dentity/main/docs/images/asteroids.png)](https://leematthewhiggins.github.io/dentity/asteroids/) | [![Entity and system counts in the browser profiler](https://raw.githubusercontent.com/LeeMatthewHiggins/dentity/main/docs/images/benchmark.png)](https://leematthewhiggins.github.io/dentity/benchmark/) |
| Use the arrow keys to steer and thrust. Press Space to fire. | Compare four simulations on your device and save the results. |

## Install

Dentity 2 requires Dart 3.4.3 or newer in the Dart 3 series. In a Dart project run `dart pub add dentity`. For Flutter use `flutter pub add dentity`.

The CLI, entity batches, queries with three to six components, dense groups, exclusion filters and change tracking require a checkout newer than hosted 2.0.0. See [migration from 1.x](https://github.com/LeeMatthewHiggins/dentity/blob/main/docs/migration.md) for changes to existing projects.

## Move an entity

Start with the concrete component types that the world can store. Here a moving object starts at 2 and travels 12 units per second. After a quarter second its position is 5.

```dart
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
}
```

Use `World.create` for common components. Each type gets a contiguous column.
Set `initialCapacity` to reserve slots up front.

## Run the examples

These [WebAssembly examples](https://leematthewhiggins.github.io/dentity/) run the Dart source in this repository. To try one locally, run `dart pub get` in the checkout, then `dart run example/damage.dart` or another file below.

| Run in your browser | What to look for | Source |
| --- | --- | --- |
| [Movement and snapshots](https://leematthewhiggins.github.io/dentity/examples/?example=dentity_example) | Move an entity and restore its position from JSON. | [dentity_example.dart](https://github.com/LeeMatthewHiggins/dentity/blob/main/example/dentity_example.dart) |
| [Safe updates](https://leematthewhiggins.github.io/dentity/examples/?example=safe_updates) | Keep a delayed hit from damaging a replacement. | [safe_updates.dart](https://github.com/LeeMatthewHiggins/dentity/blob/main/example/safe_updates.dart) |
| [Packed vectors](https://leematthewhiggins.github.io/dentity/examples/?example=packed_vectors) | Move a ship while leaving a stationary beacon alone. | [packed_vectors.dart](https://github.com/LeeMatthewHiggins/dentity/blob/main/example/packed_vectors.dart) |
| [Reusable projectiles](https://leematthewhiggins.github.io/dentity/examples/?example=reusable_batch) | Reuse a slot while the next shot keeps moving. | [reusable_batch.dart](https://github.com/LeeMatthewHiggins/dentity/blob/main/example/reusable_batch.dart) |
| [Damage and repairs](https://leematthewhiggins.github.io/dentity/examples/?example=damage) | Exclude invulnerable ships and track changed hulls. | [damage.dart](https://github.com/LeeMatthewHiggins/dentity/blob/main/example/damage.dart) |

## Generate a system

From the checkout, use the [Dart CLI](https://github.com/LeeMatthewHiggins/dentity/blob/main/docs/cli.md) to compare object components with packed vectors. Both simulations check the number of visits and the final positions.

```sh
dart run bin/dentity.dart describe --json
dart run bin/dentity.dart simulate --template packed --entities 1000 --steps 60 --json
dart run bin/dentity.dart generate --template motion --output build/ships.dart
dart run build/ships.dart
```

The [Dentity skill](https://github.com/LeeMatthewHiggins/dentity/blob/main/skills/dentity/SKILL.md) covers choosing storage, creating systems and checking entity lifetimes.

## Guides

- [Choose storage and queries](https://github.com/LeeMatthewHiggins/dentity/blob/main/docs/usage.md) for your workload.
- [Check update order and ID reuse](https://github.com/LeeMatthewHiggins/dentity/blob/main/docs/lifecycle.md) before keeping an entity across frames.
- [Save and migrate snapshots](https://github.com/LeeMatthewHiggins/dentity/blob/main/docs/versioned-saves.md) with explicit component codecs.
- [Measure a simulation](https://github.com/LeeMatthewHiggins/dentity/blob/main/benchmark/README.md) against the Dart and C++ benchmarks.

[Contributing](https://github.com/LeeMatthewHiggins/dentity/blob/main/docs/ci.md) · [Changelog](https://github.com/LeeMatthewHiggins/dentity/blob/main/CHANGELOG.md) · [MIT license](https://github.com/LeeMatthewHiggins/dentity/blob/main/LICENSE) · [We Are Mobile First](https://www.wearemobilefirst.com)
