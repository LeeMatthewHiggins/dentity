# Game runtime review

Reviewed the 1.9.1 source at `bfbe635`, including the exported library, Dart tests, package dependencies, getting started examples and Flutter consumers. The original 71 tests passed. The tables below distinguish the first review in PR #10 from the subsequent implementation.

## Recommendation

Keep Dentity as the Dart simulation layer in the games. Give it ownership of entities and component membership. Keep Flutter images, atlas pages, shader handles and the camera in the renderer. A ship can split a rock during a tick. The renderer should observe the completed split and upload the changed geometry once, even if several ticks run before the next paint.

Use `EntityRef` across delays, `query2` for repeated component pairs and `committedView` in the renderer. Measure replacement-heavy scenes separately from movement. Entity churn still has a larger cost and wider timing variation than a stable population.

[Run the example](../example/dentity_example.dart) · [Inspect the API](../lib/dentity.dart) · [Reproduce the measurements](../benchmark/README.md)

## What the library does

| Area | Current design and useful entry points | Assessment |
| --- | --- | --- |
| [World](../lib/src/world/world.dart) | `World.create(components: [Position, Velocity], systems: [Move()])` provides defaults. The three-argument constructor accepts custom managers and storage. | Good entry point for small games. Use `WorldBuilder` to bind each concrete type to its factory. The original low-level map constructor trusts its keys. |
| [Entities](../lib/src/entity/entity.dart) | `createEntity` reserves an integer slot. The manager maintains live membership, pending requests, listeners and free IDs. | Indexed reads are cheap. The same number can refer to another entity after deletion or in a different world. |
| [Components](../lib/src/component/component.dart) | One component per concrete type per entity. A column stores each type. Components are mutable objects with `clone` and `compareTo`. | A convenient mutation model for physics. Mandatory comparison adds unrelated boilerplate. An incorrect shallow clone can share state. |
| [Archetypes](../lib/src/archetype/archetype_manager_big_int.dart) | A BigInt bit mask represents the component types on an entity. Insertion-ordered buckets group IDs by mask. A filter matches supersets. | Handles more than 64 registered types. Each newly encountered combination adds a bucket. Storage still indexes objects by entity ID. |
| [Views](../lib/src/entity/entity_view.dart) and [typed pairs](../lib/src/world/world.dart) | Cache a live `viewForTypes` when you want IDs. Bind `query2<A,B>()` once when you repeatedly read both columns. | Typed iteration avoids two type lookups per visit. A live view can change between systems. Iteration order can change when an entity changes archetype. |
| [Systems](../lib/src/system.dart) | `EntitySystem` iterates a filtered view. `System` handles whole-world operations such as contacts. Processing follows constructor order. | Useful for deterministic fixed-step simulations. Callbacks are synchronous, and structural edits have specific visibility boundaries. |
| [Contiguous](../lib/src/sparse_list/contiguous_sparse_list.dart) and [map storage](../lib/src/sparse_list/simple_sparse_list.dart) | The contiguous store indexes a list of object references and uses two 32-bit links per slot to maintain insertion order. The map store allocates only occupied keys. | Use contiguous columns for common components. Sparse or very high IDs may waste memory in every contiguous column. Capacity remains at its high-water mark. |
| [Prefabs](../lib/src/entity/entity_factory.dart) | `EntityFactory.fabricate` clones each named template's components. | Useful for prototypes. A duplicate name in the constructor silently wins, whereas `addPrefab` throws. The registry and template sets are publicly mutable. |
| [Serialization](../lib/src/world/world_serialiser.dart) | Explicit component codecs and JSON tags capture committed data. Load appends decoded entities with allocated IDs. | Good for transferring component state. Versioned saves remap linked entities. Applications still own clocks, systems, seeds and schema migrations. |
| [Statistics](../lib/src/stats/world_stats.dart) | Opt-in counters, per-system timing, entity and archetype gauges, immutable snapshots. | Useful for identifying expensive systems. Same-name systems share a record. A generic system's eligible population can differ from the number it visits. |

## One simulation tick

1. Outside a step, a spawn reserves an ID. Read its components after a flush or the next step. Calling `viewForTypes` or `query2` normally commits pending creations. Use `autoFlush: false` to inspect committed state without that side effect.
2. `World.process(delta: ...)` commits pending creations and invokes systems in order. Each system sees current component fields. A change to position is visible immediately.
3. Adding or removing types on a live entity during a system queues the membership change. Dentity applies it after the system and drains deletions before the next system. A deletion queued before the tick can therefore still reach the first system.
4. A newly spawned entity inside a system waits for a creation flush. Outside the tick, `flushEntityQueues()` commits both queues without advancing time. Ring Miner uses this boundary to expose rock fragments to the renderer.
5. On success the frame count and simulation clock advance. Render the current state after all fixed ticks for this frame. Keep the display refresh rate separate from the simulation frequency.

**Failure behavior matters.** If a system throws before it returns, that system's queued membership edits are discarded. Its direct field writes, spawns and destruction requests can survive. Earlier systems may already have committed. A throwing observer can interrupt a drain. A failed world now rejects retries. Record the error and rebuild from a known state before continuing a deterministic replay.

## How to use it in these games

| Workload | Data and systems | Boundary to preserve |
| --- | --- | --- |
| Pocket Rally | Four entities each hold a racer body and driver. Driving runs before contacts, then lap timing. | Store velocity and tyre state in Dart. Draw the latest pose using the shared car and scenery atlases. |
| Ring Miner | One tug, a changing set of boulders, propulsion, drift, contact and cutter systems. A separate world updates and expires particles. | Commit fragments before the strike callback. Keep immutable rock geometry shared until cut. A cosmetic emission must never change cargo or collision results. |
| [Dentity Asteroids example](../asteroids_app/lib/basic_components.dart) | A movement system binds position and velocity with `query2`. Other systems handle input, motion and gameplay. | Construct a fresh system for every world. Cache the query with that world and discard it on reset. |

For a game like Pocket Rally, bind the car and driver columns once per system with `query2`. For a simulation like Ring Miner, use a committed view so that reading an asteroid does not trigger a spawn. Keep fragment creation and deletion in the simulation and flush before the renderer handles the cut.

The [query and change tracking example](../example/damage.dart) shows how a
renderer can drain one set of touched entities after several updates.
For the current checkout, see [the query comparison](../benchmark/QUERIES.md)
and [batch measurements](../benchmark/LIFECYCLE.md). The earlier results
below remain tied to their original revisions.

## Improvements since PR #10

| Issue | What changed | Evidence |
| --- | --- | --- |
| [#4](https://github.com/LeeMatthewHiggins/dentity/issues/4) | A lifetime token expires on cancellation or removal. Ordinary integer iteration needs no token. | [Lifetime tests](../test/entity_ref_test.dart) and [memory probe](../benchmark/references.dart) |
| [#5](https://github.com/LeeMatthewHiggins/dentity/issues/5) | `World.edit` reuses the ordered system edit queue. `committedView` avoids implicit drains. A failed world rejects retries. | [Visibility table](lifecycle.md) and [failure tests](../test/tick_failure_test.dart) |
| [#6](https://github.com/LeeMatthewHiggins/dentity/issues/6) | Typed registration supports contiguous, map and custom columns. The public column reader exposes values and IDs. | [Builder tests](../test/world_builder_test.dart) |
| [#7](https://github.com/LeeMatthewHiggins/dentity/issues/7) | Indexed links preserve order. Queries match only newly discovered buckets. Deletion reuses a list of occupied stores. | [Randomized order checks](../test/bucket_order_test.dart) and [native results](../benchmark/README.md) |
| [#8](https://github.com/LeeMatthewHiggins/dentity/issues/8) | Stable keys and two-stage restore support cyclic references and protect the running world. | [Save migration](versioned-saves.md) and [tests](../test/versioned_world_codec_test.dart) |
| [#9](https://github.com/LeeMatthewHiggins/dentity/issues/9) | A pull request workflow checks the package, web target and both Flutter apps, independently of deployment. | [Workflow](../.github/workflows/ci.yml) and [local commands](ci.md) |

## Remaining API trade-offs

Keep `clone` and `compareTo` in this release to preserve existing component
implementations. For the next major version, consider a marker component
interface and explicit copy functions for prefab and clone operations.
Use application comparators only where sorting is requested. This avoids
requiring unrelated ordering on every component. A missing copy function
would need to fail before allocating the clone, with a migration path for
existing prefabs.

A world still retains bucket metadata and column capacity at their high
water marks. Systems with constantly changing combinations may benefit
from measuring empty bucket counts. The opt-in [packed vector path](../benchmark/NUMERIC.md)
speeds up uniform motion but adds per-slot storage and slows individual field
access. The [packed vector tests](../test/packed_vector_test.dart) cover ordering,
holes, growth and replacement. Use ordinary components by default.

## Dentity 2.0 migration

Version 2.0 changes storage requirements, update order and save validation.
Use the [migration checklist](../README.md#migration-guides) when upgrading.
The [release checks](ci.md) cover the supported SDKs, consumers, API docs and
package archive. The [numeric comparison](../benchmark/NUMERIC.md) reports
desktop simulation timings. Profile each target device separately.

## Fixed findings

| Priority | Finding | Change and evidence |
| --- | --- | --- |
| High | Adding a component replaced the entity's entire query mask. Removing another component could leave a live entity invisible to a matching system. | Merge additions with existing membership. Test pending, live and recycled IDs in [lifecycle](../test/lifecycle_regression_test.dart) and [world](../test/world_regression_test.dart). |
| High | An unregistered filter silently lost its bits and could match the whole world. The validity check compared a mask with itself. | Reject unknown filters before flushing and check every requested type. Test duplicates and the 65th bit in [queries](../test/query_test.dart). |
| High | Changing membership while iterating a system could invalidate the iterator. Reading a view inside a system could also commit a partially constructed frame. | Commit structural edits in order between systems. Suppress implicit flushes during processing, guard recursive steps and handle listener queue mutations. |
| High | Worlds without systems skipped deletions. A creation destroyed before its first drain could survive. Lazy component inputs could run multiple times or change before commit. | Materialise once, preflight registered stores, cancel uncommitted spawns when deletion drains first, and drain even an empty system list. |
| High | Repeatedly adding a component before destruction stranded IDs in a different recycling pool. One live entity could exhaust a fixed store or cause unbounded growth. | Prefer the same archetype, then reuse a free ID that fits every fixed column. Regression tests repeat the cycle 100 times in a single slot and verify reuse across mixed capacities. |
| High | JSON import could leave partial records after malformed input. Duplicate tags could silently replace data. | Decode and validate before queuing, verify the owning manager and compare component keys to payload tags. See [snapshot regressions](../test/serialization_regression_test.dart). |
| High | Two managers sharing a store could allocate the same ID, overwrite each other's components and leave a broken live view. Sharing one manager across worlds could detach statistics. | A construction-time ownership guard rejects the second owner before it changes statistics or systems. Supply fresh columns from every custom factory. |
| High | Deserialization could silently depend on registration order or return a component of the wrong type. | Snapshot codec registrations, require a single match and validate the decoded concrete type. Each predicate must safely decline unrelated records. |
| Medium | Sparse lists disagreed on negative IDs. Iterating a stored null could throw. Writable index sets could corrupt the list. Small growth increments repeatedly copied the entire store. | Define insertion order, protect index traversal, support stored nulls, validate growth and amortise copying. Compare to a seeded reference map in [storage tests](../test/sparse_regression_test.dart). |
| Medium | Missing optional systems threw, a deprecated column getter always returned null and setup accepted unrelated managers. | Return null for absent systems, restore column reads and validate storage identity. Keep the low-level constructors. |
| Medium | Resetting counters lost active entities and could lead to negative counts. Timers included a full entity count and credited every entity to filtered systems. | Keep gauges across reset, report the new interval, time the actual system and count eligible entities. Generic systems report live population. |
| Medium | Some Flutter measurements timed only queue submission or included initial population in movement. | [App tests](../benchmark_app/test/benchmarks_test.dart) cover the corrected methods. The [native comparison](../benchmark/README.md) verifies population, visits and positions. |
| Low | The setup required three constructors. The README referenced a missing getter and tried to serialize raw, uncommitted components. A mock library pulled developer dependencies into applications. | Add World.create and reusable query2, [run the example](../example/dentity_example.dart) and keep Mockito in development dependencies. |

## Integration guidance

Use an EntitySystem for an operation that visits matching entities individually. Retain a typed query for each hot pair of component types. Keep components small. Store large immutable rendering assets outside the world. A fixed simulation step and a renderer can operate at different rates. Check each independently.

- A view is live. Inside a system, mutating a component's fields is immediate. Structural changes wait for the boundary before the next system. Outside systems use `world.edit` when changing membership during a loop.
- Integer IDs are local to one world and can be reused. Avoid retaining IDs after destruction, including across asynchronous asset loads. Capture `world.ref(id)` before awaiting a result.
- A callback that throws can leave earlier writes committed. There is no rollback for arbitrary systems, serializers, observers or custom stores. A fixed-capacity store can run out of slots while applying decoded input. Use a fresh world for atomic replacement of a saved game.
- Save committed data with `VersionedWorldCodec` for linked entities. Neither codec saves pending queues, timers or systems. Unmapped components are transient.
- Raw storage mutations bypass the entity manager. Reserve them for custom infrastructure. The contiguous implementation retains its high-water capacity and uses two 32-bit links per slot. Use the map-backed store for infrequent components at sparse IDs.
- A SystemStats record groups matching system names. It measures eligible entities, which can differ from actual visits for custom processing. A real-time budget must also cover input, collision detection, game logic, GPU submission and display.
