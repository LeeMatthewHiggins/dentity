# Entity lifetimes and updates

A ship fires a missile, then despawns. Its integer ID may already belong
to another ship when the missile hits. Keep the integer for the current
loop. Capture `world.ref(id)` for the delayed callback.

```dart
final target = world.ref(ship);
void onHit() {
  final position = target.read<Position>(world);
  if (position == null) return;
  position.x -= 1;
}
```

Run [the complete example](../example/safe_updates.dart) with
`dart run example/safe_updates.dart`. It checks the hit, stops the ship,
reuses its slot and resets the scene.

## Which identity to keep

| Lifetime | Use | Behavior |
| --- | --- | --- |
| One visit | `Entity` | Fast integer slot. A later occupant can reuse it. |
| Several steps in one world | `EntityRef` | `world.resolve(ref)` returns the live ID or null. Recheck after every await. |
| A save file or network session | An application key | [Versioned saves](versioned-saves.md) map keys back to destination IDs. |

Each tracked lifetime gets a unique object. Its identity serves as the
generation, so a counter can never wrap. The object holds only a slot number.
The owning world lazily allocates a table of references up to its current
slot count. Capturing the same lifetime twice returns the same object.

You can capture a pending spawn and use `ref.add`, `ref.remove` or
`ref.destroy` before it becomes readable. Reads of pending entities and
missing components return null. Deletion requests leave live entities
readable through the removal callback. After removal or cancellation the
token expires, even if its slot is immediately reused. Reads then return
null and mutation methods throw `StateError`. The same rules apply when a
callback supplies a different world. Capturing an unknown ID throws
`ArgumentError`.

## Reusable rows

`world.entityBatch(rows)` reads the outer iterable and each component
list once. The batch belongs to that world. It can mix component types.
Give each row its own mutable instances. The batch keeps them for as
long as you retain it. A packed vector may occupy only one slot at a time.

- `batch.spawn()` reserves every row. Pass `start` and `end` to select a
  half-open range. For example, `spawn(start: 4, end: 7)` reserves rows
  4, 5 and 6. Read the reserved integer ID with `batch[4]`. As with
  ordinary spawns, queries see the entity only after the creation drain.
- `batch.destroy()` accepts the same range. Idle rows are skipped and
  repeated requests are harmless. A row stays busy until cancellation or
  deletion commits, including during the removal callback. Destroying the
  entity through its ID or reference releases the row too.
- `batch.componentsAt(i)` returns the original unmodifiable list. Reset
  fields on those objects when `batch[i] == null`. The next spawn restores
  the original membership. Adding or removing components during a lifetime
  leaves the template unchanged. Cloning still copies the current entity.
- Invalid ranges fail before any command runs. If a row is already busy or
  a fixed store cannot accept a spawn, earlier successful reservations stay
  queued. Inspect the IDs before retrying. A failure during a system or
  queue drain still fails the world.
- Batch requests use the ordinary queues and callbacks. A creation listener
  may enqueue another range for the next drain. Each lifetime gets its own
  reference on demand, even if it reuses an integer ID and all its objects.

Use a pool when you expect repeated turnover. Ordinary spawns avoid
holding unused component rows between bursts. See the
[projectile example](../example/reusable_batch.dart).

## What a reader sees

A step first commits pending creations. Systems then run synchronously in
constructor order. The table describes commands issued through the world.

| Operation | Outside a step | During a system | Before the next system |
| --- | --- | --- | --- |
| Change a field | Visible immediately | Visible immediately | New value |
| Add, replace or remove a live component | Immediate, or deferred inside `edit` | Queued in call order | Applied after the system returns |
| Spawn | ID reserved, fields unavailable | ID reserved, fields unavailable | Still pending until a creation drain |
| Edit a pending spawn | Changes the pending component list | Same | Remains unreadable until creation |
| Destroy a live entity | Deletion queued | Still visible until the system ends | Removed after membership edits |
| Destroy a pending spawn | The next drain determines the outcome | Cancelled if deletion drains first | No creation callback for a cancelled spawn |

A deletion queued before a step can still reach the first system. With no
systems, the step drains deletions immediately after creations.
`flushEntityQueues()` drains creations and then deletions without advancing
time. If both requests are pending, both callbacks may run. Each drain
takes a snapshot so new requests of the same kind wait for the next drain.
Keep component storage callbacks observational. Issuing commands while
reserving a slot, validating component capacity or writing columns throws
`StateError`. Use entity listeners to queue follow-up work. A rejected
reservation outside a step leaves the slot available for the next request.

A packed vector belongs to one slot at a time. Give each spawn a new
instance or a clone. Reusing an attached instance during a commit throws
and fails the world. A removed vector retains its final coordinates and
can be attached again after removal.

## Migrating a loop outside a system

Older code often copied a list of IDs before removing a component. Use
`committedView` and an explicit edit boundary to keep membership stable
without copying the IDs.

```dart
final moving = world.committedView({Position, Velocity});
world.edit(() {
  for (final id in moving) {
    world.removeComponents(id, [Velocity]);
  }
});
world.flushEntityQueues(); // Only needed for pending spawns or deletions.
```

The callback runs synchronously. Finish async work before entering it.
A system already has this boundary. Nested edits, steps and explicit
flushes are rejected. Avoid editing a view's membership while iterating
outside a boundary.

`committedView`, `column<T>()`, `getComponent` and reads of an existing
view never trigger a flush. For compatibility, creating or retrieving a
view with `viewForTypes`, `view`, a typed query, a group or `packedQuery2` normally drains creations when
the world is idle. Pass `autoFlush: false` to suppress it.

## Queries, groups and change tracking

Bind once per world. `query2` through `query6` supply the ID, then the
required components in type argument order. `exclude: {Frozen, Hidden}`
rejects either tag. Unknown or contradictory types throw before a flush.
The filter snapshots exclusions. A newly created archetype can still match
on the next traversal. `committedView` and `viewForTypes` accept the same
filter. For a packed pair, exclusions switch to filtered iteration.

Use `group2` through `group6` for computations that can run in any order.
The first visit builds dense ID and component reference lists per matching
archetype. Overlapping groups share columns. Each active world with dense
rows also keeps one 32-bit reverse index per reserved entity slot. The
component objects and their public ID-indexed storage stay in place.
Removal fills a gap with the last row. The group's `entities` view keeps
ordinary view order, so never zip it with callback results by index.
Custom managers or custom storage fall back to ordinary iteration. Between
steps, call `world.releaseGroupStorage()` outside any traversal to free
these caches. Existing groups rebuild them on demand.

[Run the damage example](../example/damage.dart) for a complete update.
Create a separate `world.trackChanges<T>()` for each consumer. Set
`includeExisting: true` to seed the first refresh with committed values.
The tracker coalesces edits to the same lifetime until `drain()`. Reads
during rendering do not consume another consumer's changes.

| Operation | When the tracker records it |
| --- | --- |
| Add, replace or remove a component | When the storage change commits. |
| Delete an entity | On committed removal. A cancelled pending spawn emits nothing. |
| `world.patch<T>(id, update)` | Before the synchronous callback, even if it later throws. |
| Direct field assignment | Call `world.markChanged<T>(id)` yourself after editing. |
| `packedQuery2<T, V>().addScaled(dt)` | Each visited target is marked. Tracking the destination uses a per-entity loop, which costs more than the untracked vector path. |

Drain after the simulation step. The returned `EntityRef` values are in
first-touch order. Read each with `ref.read<T>(world)` to get the current
value. A missing component or expired lifetime yields null, so remove its
cached sprite. A new occupant of the same ID has a different reference.
Writes made while consuming a drain wait for the next one. Drain regularly
to bound memory and `dispose()` the tracker when the consumer leaves.
A custom component manager must forward lifecycle notifications to `super`.
Recreate trackers with the world after a failed update.

## If a callback throws

Treat the world as failed when an exception escapes a system, edit,
storage write or queue drain. Dentity rethrows the exception and sets
`hasFailed`. Retrying a step, mutation or drain then throws `StateError`
before another callback runs. Invalid input rejected before a step, such
as a negative delta, leaves the world usable.

| At failure | What remains |
| --- | --- |
| Component fields and external side effects | Writes already made remain visible. |
| Membership edits | Completed edits stay applied. The current batch drops all remaining edits. A custom store that threw mid-write can be partially updated. |
| Creation queue | A creation is committed before its entity callback. Later requests stay pending. |
| Deletion queue | The destruction callback runs before removal. A throwing callback leaves its request and subsequent requests queued. |
| Views and counters | Committed membership and completed entity counts remain inspectable. Queue gauges reflect outstanding requests. System statistics count completed systems. Archetype gauges describe the last completed refresh. |
| Clocks | A failed step adds no frame or simulation time. |

Use `committedView` for diagnostics. Never render or save a partially
updated world as a recovery point. Create a fresh world with new systems
and stores, restore a known good save and replay recorded inputs at the
same fixed deltas. Capture seeds, clocks and other application state
separately. [Failure and replay tests](../test/tick_failure_test.dart)
show the observable state at each boundary.
