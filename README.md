# Dentity

Dentity is an entity component system for Dart and Flutter. Each entity has an integer ID. Components hold the data, and systems update matching entities in the order you choose.

[Play Asteroids](https://leematthewhiggins.github.io/dentity/asteroids/) · [Explore the benchmarks](https://leematthewhiggins.github.io/dentity/benchmark/) · [API reference](https://pub.dev/documentation/dentity/latest/) · [Upgrade from 1.x](#migration-guides)

## Installation

Dentity 2 requires Dart 3.4.3 or later in the Dart 3 series. It has no
runtime dependencies. Add it from the root of a Dart project.

```sh
dart pub add dentity
```

For Flutter, run `flutter pub add dentity`. Import
`package:dentity/dentity.dart` in either project. If you are upgrading,
set the dependency to `dentity: ^2.0.0` and read the
[migration guide](#migration-guides) before running your tests.

### Try the examples

From a [source checkout](https://github.com/LeeMatthewHiggins/dentity),
run `dart pub get` once, then pick an example.

| Command | What it demonstrates |
| --- | --- |
| `dart run example/dentity_example.dart` | Move an entity and restore its position from JSON. |
| `dart run example/safe_updates.dart` | Handle a delayed hit after an ID is reused or the scene resets. |
| `dart run example/packed_vectors.dart` | Move a ship with packed vectors while a beacon stays still. |
| `dart run example/reusable_batch.dart` | Recycle one projectile while a second keeps moving. Requires the new batch API in this checkout. |
| `dart run example/damage.dart` | Filter invulnerable ships, apply damage and refresh only the hulls that changed. |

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
| Apply the same linear update to many vectors | Bind `world.packedQuery2<Position, Velocity>()` to packed columns and call `addScaled(seconds)`. |
| Visit entities with a custom filter | Extend `EntitySystem`, override `filterTypes` and implement `processEntity`. |
| Find a system | `world.getSystem<Move>()` returns the first matching system or null. |

The following APIs are available in this checkout after 2.0.0. Bind a
`query2` through `query6` to receive the ID and components in the order
you specified. `exclude` skips an entity if it has **any** excluded type.
This [damage example](https://github.com/LeeMatthewHiggins/dentity/blob/main/example/damage.dart) only refreshes the display when
a hit penetrates the armour.

```dart
final hits = world.query3<Hull, Hit, Armour>(
  exclude: {Invulnerable},
  autoFlush: false,
);
final changes = world.trackChanges<Hull>();
hits.forEach((id, hull, hit, armour) {
  final damage = hit.power - armour.rating;
  if (damage > 0) {
    hull.hp -= damage;
    world.markChanged<Hull>(id);
  }
});
for (final ref in changes.drain()) {
  print(ref.read<Hull>(world)?.hp);
}
changes.dispose();
```

Keep the query and tracker between steps in a game. Use `patch` for a
single field edit. Ordinary Dart assignments require `markChanged`.
Committed additions, replacements, removals and `addScaled` updates are
tracked automatically. Each consumer drains its own set of lifetimes.

For independent updates, try `group2` through `group6` with the same arguments.
Groups keep dense arrays of component references. They cost memory, can
reorder visits after removal and can slow frequent edits. Start with an
ordered query for collisions or game rules that depend on order.
[Read the lifecycle guide](https://github.com/LeeMatthewHiggins/dentity/blob/main/docs/lifecycle.md#queries-groups-and-change-tracking)
and [compare timings](https://github.com/LeeMatthewHiggins/dentity/blob/main/benchmark/QUERIES.md) before choosing.

Views are live. Reusing a view across frames picks up matching spawns and removals. Dentity caches views by required and excluded component types. An unregistered type in a filter throws `ArgumentError`.

A system receives a read-only interface to component storage. The components themselves are mutable. Edit their fields directly, and use `world.addComponents(id, [Velocity(4)])` or `world.removeComponents(id, [Velocity])` to change membership. Writing to raw component arrays bypasses view tracking. Outside a system, wrap a loop that changes membership in `world.edit(() { ... })`. Dentity applies the edits in order after the loop.

### Move many objects in two dimensions

Use a packed pair when the same rule moves every object. This example
defines its own two-dimensional types. Keep the inherited `x` and `y`
accessors so that field edits and bulk updates share the same data.

```dart
import 'package:dentity/dentity.dart';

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

void main() {
  final world = (WorldBuilder()
        ..register<Position>(storage: PackedVector2List<Position>.new)
        ..register<Velocity>(storage: PackedVector2List<Velocity>.new))
      .build();
  final ship = world.createEntity([Position(10, 5), Velocity(4, -2)]);
  world.createEntity([Position(3, 7)]); // Stationary beacon.
  final movers = world.packedQuery2<Position, Velocity>();
  final count = movers.addScaled(0.5);
  final position = world.getComponent<Position>(ship)!;
  print('Moved $count ship to (${position.x}, ${position.y})');
}
```

In a [movement system](https://github.com/LeeMatthewHiggins/dentity/blob/v2.0.0/example/packed_vectors.dart), bind once and call
`addScaled(seconds)` each step. It updates both coordinates
on the first component and returns the number of matching entities. A beacon
without velocity stays put. Field edits are visible to the next bulk update.
Give each slot its own component instance. Removing or replacing a component
leaves the old object with its last values.

Use ordinary components and `query2` for per-entity callbacks, ordered logic
or mostly empty columns. Packed storage retains a numeric buffer alongside
the objects, and individual field access costs more. See the
[measurements and trade-offs](https://github.com/LeeMatthewHiggins/dentity/blob/v2.0.0/benchmark/NUMERIC.md).

## Reuse projectiles with an entity batch

**Available in this checkout after 2.0.0.** Build a batch when the same
components will be used repeatedly. Each row holds the components for one
entity. Keep the batch between frames. Use the world and two-dimensional types
from the packed example above.

```dart
final shots = world.entityBatch([
  [Position(0, 0), Velocity(8, 0)],
  [Position(0, 0), Velocity(0, 4)],
]);
shots.spawn();
world.flushEntityQueues();
final first = world.ref(shots[0]!);

shots.destroy(end: 1); // Leave the second shot alone.
world.flushEntityQueues();
final shotPosition = shots.componentsAt(0).first as Position;
shotPosition.x = 12;
shots.spawn(end: 1);
world.flushEntityQueues();
assert(world.resolve(first) == null);
```

`shots[i]` is null when the row is available. Wait for deletion to commit
before resetting its fields. A new lifetime can reuse the ID and the
component objects. Any direct references to the old components will see
the new values. Keep an `EntityRef` for delayed work. Use ordinary
`createEntity` when you need independent objects.

The [runnable example](https://github.com/LeeMatthewHiggins/dentity/blob/main/example/reusable_batch.dart) uses packed vectors.
The [lifecycle guide](https://github.com/LeeMatthewHiggins/dentity/blob/main/docs/lifecycle.md#reusable-rows) covers range errors,
pending edits and callbacks. See the [measurements](https://github.com/LeeMatthewHiggins/dentity/blob/main/benchmark/LIFECYCLE.md)
for the cost of keeping those rows in memory.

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

See the [runnable example](https://github.com/LeeMatthewHiggins/dentity/blob/v2.0.0/example/safe_updates.dart) for a delayed hit
after deletion, slot reuse and a scene reset. Use an application key for
a save file.

### Recover from a failed step

If a system, observer or storage write throws during an update,
`world.hasFailed` becomes true. Earlier writes can remain visible.
Dentity refuses another step or flush to prevent duplicate effects.
Rebuild the world and replay from a known good state. See the
[visibility table and recovery guide](https://github.com/LeeMatthewHiggins/dentity/blob/v2.0.0/docs/lifecycle.md).

## Save and restore components

Choose `VersionedWorldCodec` for a replacement save or for entities that
reference each other. It reserves the destination IDs in a fresh world,
then resolves links using your stable keys. Swap worlds only after
`restore` succeeds. The [save guide](https://github.com/LeeMatthewHiggins/dentity/blob/v2.0.0/docs/versioned-saves.md) walks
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

From a source checkout, run `dart run benchmark/query.dart --smoke` to check visits, IDs and final
positions. The [benchmark guide](https://github.com/LeeMatthewHiggins/dentity/blob/main/benchmark/README.md) covers native builds,
replacement of 1% of the population per step, mixed archetypes, allocation
measurements, Android profiles and comparisons with three Dart libraries
and C++ EnTT. Timings cover simulation work only.

The [Flutter benchmark app](https://github.com/LeeMatthewHiggins/dentity/tree/main/benchmark_app) provides interactive workloads. The [Asteroids demo](https://github.com/LeeMatthewHiggins/dentity/tree/main/asteroids_app) demonstrates [collisions, projectiles and shields](https://github.com/LeeMatthewHiggins/dentity/blob/main/asteroids_app/lib/asteroids_systems.dart).

## Migration guides

### From 1.9.x to 2.0

Existing components can keep `clone` and `compareTo`. The three-argument
`World` constructor still works. Typed queries and packed storage are optional.

1. **Check setup.** Import the public library. Several internal files are
   now parts of another Dart library. Register every component used in a
   filter exactly once. Give each world fresh managers, systems and empty
   stores. The world copies the list of systems at construction.
2. **Check custom storage.** Stores that extend `SparseList<T>` inherit
   `elementType`. Direct implementations must add `Type get elementType => T;`.
   Read columns through `world.column<T>()` and change membership through
   `world.addComponents` or `world.removeComponents`.
3. **Check update order.** Field changes are immediate. A system's membership
   edits to live entities become visible to the next system. Spawns wait
   for the next creation flush. Move explicit flushes outside systems.
   Wrap edits during external iteration in `world.edit`. If a step fails,
   rebuild from known state. See [lifecycle and recovery](https://github.com/LeeMatthewHiggins/dentity/blob/v2.0.0/docs/lifecycle.md).
4. **Check existing saves.** Flush before saving to include pending changes.
   Register all serializers before constructing the codec. Ensure that
   `canSerialize` accepts the component, each JSON key matches its `_type`
   and exactly one decoder returns the registered concrete type.
   World loads validate all records through `EntitySerialiser.decodeEntity`
   before allocating IDs. Move custom decoding from `deserializeEntity` to
   `decodeEntity` if it needs to run during a world load.
5. **Check statistics.** Reset now preserves live gauges. Read `activeCount`
   for current population and `totalCreated` for creations since reset.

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

From a source checkout, run `dart analyze lib`, `dart analyze test`, `dart analyze example`, `dart test`
and `dallow analyze .`.
Regenerate the typed query code with `dart tool/generate_queries.dart` after changing its template.
The [contributor checklist](https://github.com/LeeMatthewHiggins/dentity/blob/main/docs/ci.md) covers the minimum SDK, Node,
Flutter consumers, package checks and reproducible benchmark diagnostics.

[MIT license](https://github.com/LeeMatthewHiggins/dentity/blob/main/LICENSE) · [We Are Mobile First](https://www.wearemobilefirst.com)
