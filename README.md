# Dentity

Dentity is an entity component system for Dart and Flutter. Each entity has an integer ID. Components hold the data, and systems update matching entities in the order you choose.

[Play Asteroids](https://leematthewhiggins.github.io/dentity/asteroids/) · [Explore the benchmarks](https://leematthewhiggins.github.io/dentity/benchmark/) · [Read the published 1.9.1 docs](https://pub.dev/packages/dentity/versions/1.9.1)

## Installation

Use `dart pub add dentity` for the published package. **This checkout includes unreleased changes.** The published 1.9.1 package predates `World.create`, `query2` and the lifecycle fixes described below. To try these changes, run the following commands from the checkout.

```sh
dart pub get
dart run example/dentity_example.dart
dart test
```

To try the checkout from a sibling project, point the app's dependency at the local folder, then run `dart pub get` or `flutter pub get`.

```yaml
dependencies:
  dentity:
    path: ../dentity
```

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

`World.create` uses contiguous storage and a bit per component type. Set `initialCapacity` to reserve slots in each column. Use the original `World(componentManager, entityManager, systems)` constructor for custom storage. Give each world a fresh component manager, entity manager, set of storage columns and system instances. A second manager cannot claim the same storage and a second world cannot claim the same entity manager. If a system throws while attaching, create fresh managers before retrying.

## Choose a query

| Task | API |
| --- | --- |
| Read one component | `world.getComponent<Position>(id)` returns the component or null. |
| Find matching IDs | `world.viewForTypes({Position, Velocity})` includes entities with additional components. An empty filter matches all live IDs. |
| Update a pair every step | Keep a `world.query2<Position, Velocity>()` and call `forEach`. It binds the two columns once and looks up current occupants on each visit. |
| Visit entities with a custom filter | Extend `EntitySystem`, override `filterTypes` and implement `processEntity`. |
| Find a system | `world.getSystem<Move>()` returns the first matching system or null. |

Views are live. Reusing a view across frames picks up matching spawns and removals. Dentity caches views by archetype, the set of component types. An unregistered type in a filter throws `ArgumentError`.

A system receives a read-only interface to component storage. The components themselves are mutable. Edit their fields directly, and use `world.addComponents(id, [Velocity(4)])` or `world.removeComponents(id, [Velocity])` to change membership. Writing to raw component arrays bypasses view tracking. Outside a system, finish iterating a live view before changing its membership.

## When changes take effect

- `createEntity` reserves an ID and snapshots the component list. It retains the supplied component objects. Use `cloneEntity` when you need copies and implement `clone` to copy any nested mutable data.
- `process` commits pending creations, then runs systems in order. Component field edits are immediate. Structural edits requested by a system take effect when that system finishes. A spawn during a system waits for the next creation flush.
- `destroyEntity` queues removal. The queue drains after each system, or during `process` if there are no systems. A deletion requested before the step can therefore still be visible to the first system.
- Outside a step, `flushEntityQueues()` commits creations and deletions without advancing the clock. Asking the world for a view or query also commits pending creations by default. Pass `autoFlush: false` to inspect the current population. Reading a cached view does not flush queues.
- Inside a step, asking for a view leaves spawns queued. Calling `process` or `flushEntityQueues` recursively throws `StateError`.

**IDs can be recycled.** Dentity prefers a free slot from the same archetype and can reuse a compatible slot from another archetype. Discard an ID when its entity dies. For cross-world references, saved games or delayed callbacks, use a stable application key. An old integer can refer to a different object by the time a callback runs.

## Save and restore components

Add `import 'dart:convert';` beside the Dentity import, then define a codec for position. Each JSON representation needs a unique, nonempty `_type` tag. Components without serializers, or whose serializer returns null, are transient.

```dart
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
```

The codec snapshots the type-to-serializer map when constructed. Make `canDeserialize` a side-effect-free test that accepts any input and returns false for unrelated records. Exactly one serializer must accept a record and return the concrete component type registered for it.

Add this function to the example above and call `saveAndRestore(world, id, x)` after the first step. It saves the one live entity, removes it, then loads its position under a newly allocated ID. The velocity is omitted.

```dart
void saveAndRestore(World world, Entity id, double x) {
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
```

`WorldSerialiserJson` saves committed component data. Flush pending work before saving if you need it included. The snapshot omits IDs, simulation time and system state. Loading appends entities to the destination world. Decoding validates all records before queuing any creations. If a fixed-capacity store fills during allocation, earlier creations can remain queued. Use a new world to isolate a load that might exceed capacity.

## Profile a simulation

Pass `enableStats: true` to collect statistics. Otherwise `world.stats` is null. Read `world.stats!.snapshot()` for a point-in-time report. Call `world.stats!.reset()` after warmup to start a new measurement window. Reset clears interval counters and timings while preserving live population, queue sizes and archetype counts. The world's own `frameCount` and `worldTime` continue advancing.

System timings are grouped by `System.name`. Override it to distinguish multiple systems of the same type. `totalEntitiesProcessed` counts the matching view size at entry to an `EntitySystem`. For a general `System` it counts the live world population, even if the system visits a smaller subset.

The native harness checks visits, IDs and final positions while timing movement, statistics and replacement of 1% of the population per step. Run `dart run benchmark/runtime.dart` and `dart run benchmark/query.dart` for a quick check. For reproducible release measurements, see the [native benchmark instructions and results](https://github.com/LeeMatthewHiggins/dentity/blob/main/benchmark/README.md). The [Flutter benchmark app](https://github.com/LeeMatthewHiggins/dentity/tree/main/benchmark_app) provides interactive workloads. The [Asteroids demo](https://github.com/LeeMatthewHiggins/dentity/tree/main/asteroids_app) demonstrates [collisions, projectiles and shields](https://github.com/LeeMatthewHiggins/dentity/blob/main/asteroids_app/lib/asteroids_systems.dart).

## Migration guides

### From 1.9.1 to this checkout

Existing worlds can keep the three-argument constructor. Register every component type used in filters. Move code that depends on a structural change to a later system. Replace explicit queue flushes inside systems with a flush at a step boundary. If you reset statistics, read the live population from `activeCount` and creations in the new window from `totalCreated`.

### From 1.8.x and earlier

In 1.9, `EntitySystem.processEntity` receives a `ComponentManagerReadOnlyInterface` as its second parameter. This replaces the old `EntityComposition` and the type-to-list map used in 1.5. Read components with `manager.getComponent<T>(id)` or `view.getComponent<T>(id)`. A one-entity callback can still use the same position and velocity types shown above.

```dart
class MoveOne extends EntitySystem {
  @override
  Set<Type> get filterTypes => const {Position, Velocity};

  @override
  void processEntity(
    Entity id,
    ComponentManagerReadOnlyInterface manager,
    Duration delta,
  ) {
    final p = manager.getComponent<Position>(id)!;
    final v = manager.getComponent<Velocity>(id)!;
    p.x += v.dx * delta.inMicroseconds / Duration.microsecondsPerSecond;
  }
}
```

## Contributing

Run `dart analyze lib test example benchmark` and `dart test` before opening a pull request. For a change to a bundled app, run `flutter pub get` and `flutter test` in its directory.

[MIT license](https://github.com/LeeMatthewHiggins/dentity/blob/main/LICENSE) · [We Are Mobile First](https://www.wearemobilefirst.com)
