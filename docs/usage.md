# Dentity recipes

[Move an entity](../README.md#move-an-entity) · [Run the examples](https://leematthewhiggins.github.io/dentity/examples/) · [Update rules](lifecycle.md)

The first example extends the `Position`, `Velocity` and `Move` types from the [quick start](../README.md#move-an-entity).

## Choose storage per component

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
  world.createEntity([Position(3, 7)]);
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

shots.destroy(end: 1);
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
