# Dentity

Dentity is an entity component system for Dart and Flutter. Each entity has an integer ID. Components hold the data, and systems update matching entities in the order you choose.

[Play Asteroids](https://leematthewhiggins.github.io/dentity/asteroids/) · [Explore the benchmarks](https://leematthewhiggins.github.io/dentity/benchmark/) · [Read the published 1.9.1 docs](https://pub.dev/packages/dentity/versions/1.9.1)

## Installation

Use `dart pub add dentity` for the published package. **This checkout includes unreleased changes.** The published 1.9.1 package predates the world builder, typed queries, lifetime checks and versioned saves below. To try these changes, run the following commands from the checkout.

```sh
dart pub get
dart run example/dentity_example.dart
dart run example/safe_updates.dart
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

Use `World.create` for common components. Each type gets a contiguous column.
Set `initialCapacity` to reserve slots up front.

### Choose storage per component

Use `WorldBuilder` when only a few entities need a particular component.
Here every entity has a position, but only moving entities need a velocity.

```dart
final builder = WorldBuilder()
  ..register<Position>()
  ..register<Velocity>(storage: SimpleSparseList<Velocity>.new);
final world = builder.build(systems: [Move()]);
final positions = world.column<Position>();
final id = world.createEntity([Position(3)]);
world.flushEntityQueues();
positions[id]!.x += 2;
```

A column follows growth, replacement and ID reuse. You can update a field
through it. Change membership through the world. Each factory must return
a fresh, empty store of its registered type. The builder rejects duplicate
types and incorrectly narrowed stores before gameplay. Reuse the builder
when rebuilding a scene and supply fresh systems on each call.

## Choose a query

| Task | API |
| --- | --- |
| Read a column repeatedly | Bind `world.column<Position>()`, then use `positions[id]`. |
| Inspect current membership without applying spawns | `world.committedView({Position})` returns a live view. |
| Read one component | `world.getComponent<Position>(id)` returns the component or null. |
| Find matching IDs | `world.viewForTypes({Position, Velocity})` includes entities with additional components. An empty filter matches all live IDs. |
| Update a pair every step | Keep a `world.query2<Position, Velocity>()` and call `forEach`. It binds the two columns once and looks up current occupants on each visit. |
| Visit entities with a custom filter | Extend `EntitySystem`, override `filterTypes` and implement `processEntity`. |
| Find a system | `world.getSystem<Move>()` returns the first matching system or null. |

Views are live. Reusing a view across frames picks up matching spawns and removals. Dentity caches views by archetype, the set of component types. An unregistered type in a filter throws `ArgumentError`.

A system receives a read-only interface to component storage. The components themselves are mutable. Edit their fields directly, and use `world.addComponents(id, [Velocity(4)])` or `world.removeComponents(id, [Velocity])` to change membership. Writing to raw component arrays bypasses view tracking. Outside a system, wrap a loop that changes membership in `world.edit(() { ... })`. Dentity applies the edits in order after the loop.

## When changes take effect

- `createEntity` reserves an ID and snapshots the component list. It retains the supplied component objects. Use `cloneEntity` when you need copies and implement `clone` to copy any nested mutable data.
- `process` commits pending creations, then runs systems in order. Component field edits are immediate. Structural edits requested by a system take effect when that system finishes. A spawn during a system waits for the next creation flush.
- `destroyEntity` queues removal. The queue drains after each system, or during `process` if there are no systems. A deletion requested before the step can therefore still be visible to the first system.
- Outside a step, `flushEntityQueues()` commits creations and deletions without advancing the clock. Asking the world for a view or query also commits pending creations by default. Pass `autoFlush: false` to inspect the current population. Reading a cached view does not flush queues.
- Inside a step, asking for a view leaves spawns queued. Calling `process` or `flushEntityQueues` recursively throws `StateError`.

### Keep a reference across a delay

A destroyed entity's ID can be reused by a different entity. Capture the
original lifetime before scheduling an event. An expired reference returns
null on a read. A mutation through it throws `StateError`.

```dart
final target = world.ref(id);
void onHit() {
  final position = target.read<Position>(world);
  if (position != null) position.x -= 1;
}
```

See the [runnable example](example/safe_updates.dart) for a delayed hit
after deletion, slot reuse and a scene reset. Use an application key for
a save file.

### Recover from a failed step

If a system, observer or storage write throws during an update,
`world.hasFailed` becomes true. Earlier writes can remain visible.
Dentity refuses another step or flush to prevent duplicate effects.
Rebuild the world and replay from a known good state. See the
[visibility table and recovery guide](docs/lifecycle.md).

## Save and restore components

Choose `VersionedWorldCodec` for a replacement save or for entities that
reference each other. It reserves the destination IDs in a fresh world,
then resolves links using your stable keys. Swap worlds only after
`restore` succeeds. The [save guide](docs/versioned-saves.md) walks
through a cyclic pair of targets and how to import older saves.

Use `WorldSerialiserJson` to append independent entities. The example
below saves a position and deliberately leaves out velocity.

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

Run `dart run benchmark/query.dart --smoke` to check visits, IDs and final
positions. The [benchmark guide](benchmark/README.md) covers native builds,
replacement of 1% of the population per step, mixed archetypes, allocation
measurements, Android profiles and comparisons with three Dart libraries
and C++ EnTT. Timings cover simulation work only.

The [Flutter benchmark app](https://github.com/LeeMatthewHiggins/dentity/tree/main/benchmark_app) provides interactive workloads. The [Asteroids demo](https://github.com/LeeMatthewHiggins/dentity/tree/main/asteroids_app) demonstrates [collisions, projectiles and shields](https://github.com/LeeMatthewHiggins/dentity/blob/main/asteroids_app/lib/asteroids_systems.dart).

## Migration guides

### From 1.9.1 to this checkout

Existing worlds can keep the three-argument constructor. Register every component type used in filters. Move code that depends on a structural change to a later system. Replace explicit queue flushes inside systems with a flush at a step boundary. If you reset statistics, read the live population from `activeCount` and creations in the new window from `totalCreated`.

For custom storage, the three-argument `World` constructor remains
available. Supply fresh managers and empty columns for every world.
Move raw array readers to `world.column<T>()` and writes to
`world.addComponents` or `world.removeComponents`. Custom stores that
extend `SparseList<T>` inherit `elementType`. Stores that implement the
interface directly must add `Type get elementType => T;`. Import the
public `package:dentity/dentity.dart` library. Internal files can be parts
of a larger Dart library.

Existing components keep their `clone` and `compareTo` implementations.
Clone nested mutable fields when two entities should be independent.
Ordering is never consulted by movement queries.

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

Run `dart analyze lib test example`, `dart test` and `dallow analyze .`.
The [contributor checklist](docs/ci.md) covers the minimum SDK, Node,
Flutter consumers, package checks and reproducible benchmark diagnostics.

[MIT license](https://github.com/LeeMatthewHiggins/dentity/blob/main/LICENSE) · [We Are Mobile First](https://www.wearemobilefirst.com)
