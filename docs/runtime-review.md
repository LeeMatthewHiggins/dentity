# Game runtime review

Reviewed the 1.9.1 source at `bfbe635`, including the exported library, Dart tests, package dependencies, getting started examples and Flutter consumers. The original 71 tests passed. This review separates the revised local checkout from proposed future work.

## Recommendation

Keep Dentity as the Dart simulation layer in the games. Give it ownership of entities and component membership. Keep Flutter images, atlas pages, shader handles and the camera in the renderer. A ship can split a rock during a tick. The renderer should observe the completed split and upload the changed geometry once, even if several ticks run before the next paint.

The storage fixes and typed query make Dentity practical for these examples. The largest remaining correctness risk is holding a recycled integer ID across a delay. The main performance question is how much work a busy frame spends changing membership and allocating objects. Prioritize those two issues ahead of another storage rewrite.

[Run the example](../example/dentity_example.dart) · [Inspect the API](../lib/dentity.dart) · [Reproduce the measurements](../benchmark/README.md)

## What the library does

| Area | Current design and useful entry points | Assessment |
| --- | --- | --- |
| [World](../lib/src/world/world.dart) | `World.create(components: [Position, Velocity], systems: [Move()])` provides defaults. The three-argument constructor accepts custom managers and storage. | Good entry point for small games. Advanced setup still permits invalid type and storage pairings in user factories. |
| [Entities](../lib/src/entity/entity.dart) | `createEntity` reserves an integer slot. The manager maintains live membership, pending requests, listeners and free IDs. | Indexed reads are cheap. The same number can refer to another entity after deletion or in a different world. |
| [Components](../lib/src/component/component.dart) | One component per concrete type per entity. A column stores each type. Components are mutable objects with `clone` and `compareTo`. | A convenient mutation model for physics. Mandatory comparison adds unrelated boilerplate. An incorrect shallow clone can share state. |
| [Archetypes](../lib/src/archetype/archetype_manager_big_int.dart) | A BigInt bit mask represents the component types on an entity. Membership sets group IDs by mask. A filter matches supersets. | Handles more than 64 registered types. Each newly encountered combination adds a bucket. Storage still indexes objects by entity ID. |
| [Views](../lib/src/entity/entity_view.dart) and [typed pairs](../lib/src/world/world.dart) | Cache a live `viewForTypes` when you want IDs. Bind `query2<A,B>()` once when you repeatedly read both columns. | Typed iteration avoids two type lookups per visit. A live view can change between systems. Iteration order can change when an entity changes archetype. |
| [Systems](../lib/src/system.dart) | `EntitySystem` iterates a filtered view. `System` handles whole-world operations such as contacts. Processing follows constructor order. | Useful for deterministic fixed-step simulations. Callbacks are synchronous, and structural edits have specific visibility boundaries. |
| [Contiguous](../lib/src/sparse_list/contiguous_sparse_list.dart) and [map storage](../lib/src/sparse_list/simple_sparse_list.dart) | The contiguous store indexes a list of object references and uses two 32-bit links per slot to maintain insertion order. The map store allocates only occupied keys. | Use contiguous columns for common components. Sparse or very high IDs may waste memory in every contiguous column. Capacity remains at its high-water mark. |
| [Prefabs](../lib/src/entity/entity_factory.dart) | `EntityFactory.fabricate` clones each named template's components. | Useful for prototypes. A duplicate name in the constructor silently wins, whereas `addPrefab` throws. The registry and template sets are publicly mutable. |
| [Serialization](../lib/src/world/world_serialiser.dart) | Explicit component codecs and JSON tags capture committed data. Load appends decoded entities with allocated IDs. | Good for transferring component state. Restoring references, clocks, systems, random seeds and schema migration requires an application policy. |
| [Statistics](../lib/src/stats/world_stats.dart) | Opt-in counters, per-system timing, entity and archetype gauges, immutable snapshots. | Useful for identifying expensive systems. Same-name systems share a record. A generic system's eligible population can differ from the number it visits. |

## One simulation tick

1. Outside a step, a spawn reserves an ID. Read its components after a flush or the next step. Calling `viewForTypes` or `query2` normally commits pending creations. Use `autoFlush: false` to inspect committed state without that side effect.
2. `World.process(delta: ...)` commits pending creations and invokes systems in order. Each system sees current component fields. A change to position is visible immediately.
3. Adding or removing types on a live entity during a system queues the membership change. Dentity applies it after the system and drains deletions before the next system. A deletion queued before the tick can therefore still reach the first system.
4. A newly spawned entity inside a system waits for a creation flush. Outside the tick, `flushEntityQueues()` commits both queues without advancing time. Ring Miner uses this boundary to expose rock fragments to the renderer.
5. On success the frame count and simulation clock advance. Render the current state after all fixed ticks for this frame. Keep the display refresh rate separate from the simulation frequency.

**Failure behavior matters.** If a system throws before it returns, that system's queued membership edits are discarded. Its direct field writes, spawns and destruction requests can survive. Earlier systems may already have committed. A throwing observer can interrupt a drain. Treat the current tick as failed, record the error and rebuild from a known state before continuing a deterministic replay.

## How to use it in these games

| Workload | Data and systems | Boundary to preserve |
| --- | --- | --- |
| Pocket Rally | Four entities each hold a racer body and driver. Driving runs before contacts, then lap timing. | Store velocity and tyre state in Dart. Draw the latest pose using the shared car and scenery atlases. |
| Ring Miner | One tug, a changing set of boulders, propulsion, drift, contact and cutter systems. A separate world updates and expires particles. | Commit fragments before the strike callback. Keep immutable rock geometry shared until cut. A cosmetic emission must never change cargo or collision results. |
| [Dentity Asteroids example](../asteroids_app/lib/basic_components.dart) | A movement system binds position and velocity with `query2`. Other systems handle input, motion and gameplay. | Construct a fresh system for every world. Cache the query with that world and discard it on reset. |

The two MegaSprite examples use the public 1.9.1-compatible system API. A local path override selects the revised implementation. Once the reviewed version is published, simplify their custom setup with `World.create` where the default capacity fits. Profile before changing the four-car loop. The two-column query is most valuable when many entities share a hot component pair.

## What the measurements justify

Native Dart AOT on an Apple M3 Pro, four paired passes, 240 measured ticks per case per pass. Ranges are the lowest and highest run medians. All twelve runs agreed on population, visits, unique IDs, final positions and checksums. The later ownership checks run at construction and the codec checks run during save and load. Neither is part of the timed movement loop.

| 100,000 movers | Original 1.9.1 | Revised, same API | Revised, typed query |
| --- | ---: | ---: | ---: |
| Movement | 1.895–2.094 ms | 1.752–2.186 ms | 0.987–1.339 ms |
| Movement with statistics | 2.425–2.665 ms | 1.753–1.975 ms | 0.990–1.129 ms |
| Replace 1,000 each tick and move | 3.322–3.967 ms | 3.206–3.973 ms | 2.464–3.222 ms |
| Replacement ticks over 8.33 ms | 8 / 960 | 2 / 960 | 3 / 960 |

The typed query reduced paired median movement time by 36–48%. It won the median in all measured cases. At 10,000 movers the original API's churn case regressed on three passes by up to 0.016 ms. At 100,000 the typed query's worst churn step was 9.075 ms. The simple movement case excludes game logic, collision pairs, upload, rasterization and presentation. Use the [raw measurements and reproduction steps](../benchmark/README.md) before extrapolating to a device.

## Proposed changes in priority order

These are proposals. The table of fixes below describes the implemented changes.

| Priority | Change | Why and how to verify |
| --- | --- | --- |
| 1 · [#4](https://github.com/LeeMatthewHiggins/dentity/issues/4) | Offer an optional generation-checked handle with world identity, slot and generation. Retain integer IDs in hot loops. | A delayed callback could apply damage to a newly allocated rock. Test stale reads, writes and deletes, cancellation, same-slot reuse, foreign worlds and world reset. Measure the additional bytes per slot and lookup cost. |
| 2 · [#5](https://github.com/LeeMatthewHiggins/dentity/issues/5) | Specify a failed-tick policy and expose an explicit structural command buffer. Separate a read-only query from a flush operation in the next major API. | Unexpected flushes and partial failure complicate replay. Test exceptions in each phase and define whether pending commands are retained, dropped or require a reset. Preserve current timing for existing callers until migration. |
| 3 · [#6](https://github.com/LeeMatthewHiggins/dentity/issues/6) | Introduce typed component registration and read-only column views. Deprecate public raw mutation where possible. Make ordering and cloning independent capabilities. | Have the compiler catch a velocity store registered under position. Verify invalid registrations fail at setup and direct column edits cannot invalidate live queries. Removing mandatory comparison needs a major-version migration. |
| 4 · [#7](https://github.com/LeeMatthewHiggins/dentity/issues/7) | Profile deletion and mixed archetypes before optimizing further. Try removing only the columns in the current mask. Compare cached bucket updates and a compact active-ID list. | Deletion currently checks every registered store. Benchmark 8, 32 and 128 types, rare components, bursty splits, several systems, clustered IDs, allocations, p99 and worst ticks. Preserve ordering and listener behavior. |
| 5 · [#8](https://github.com/LeeMatthewHiggins/dentity/issues/8) | Version saved data and use stable application keys to remap references. Add a staging-world restore option and explicit prefab-name policy. | Test old saves, missing types, duplicate names, broken references and capacity failure without damaging a running game. Keep unknown data policy explicit. |
| 6 · [#9](https://github.com/LeeMatthewHiggins/dentity/issues/9) | Add CI coverage for minimum and current Dart SDKs, both example consumers and native mobile profiling. | Include a deterministic flight replay and race completion tests. Record simulation, build, raster and missed intervals separately. Treat timing comparisons on shared CI machines as diagnostics. |

## Release guidance

The reviewed checkout changes behavior for unknown types, shared managers, mutations during a tick, validation of save data and statistics reset. Document these in migration notes and assess a major version before publishing. Keep the published dependency available for compatibility checks. Run the VM suite, examples, analyzer, API docs, a package dry run and at least one representative device workload before claiming performance on that device.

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

Use an EntitySystem for an operation that visits matching entities individually. Retain a typed query for each hot pair of component types. Keep components small and reference heavy, immutable render assets externally. A fixed simulation step and a renderer can operate at different rates. Check each independently.

- A view is live. Inside a system, mutating a component's fields is immediate. Structural changes wait for the boundary before the next system. Outside systems, finish iterating or snapshot the IDs before changing membership.
- Integer IDs are local to one world and can be reused. Avoid retaining IDs after destruction, including across asynchronous asset loads. A generation-aware handle would be a useful future API.
- A callback that throws can leave earlier writes committed. There is no rollback for arbitrary systems, serializers, observers or custom stores. A fixed-capacity store can run out of slots while applying decoded input. Use a fresh world for atomic replacement of a saved game.
- JSON represents committed registered component data. It does not restore IDs, cross-entity references, pending queues, timers or systems. Unmapped serializers are treated as transient.
- Raw storage mutations bypass the entity manager. Reserve them for custom infrastructure. The contiguous implementation retains its high-water capacity and uses two 32-bit links per slot. Use the map-backed store for infrequent components at sparse IDs.
- A SystemStats record groups matching system names. It measures eligible entities, which can differ from actual visits for custom processing. A real-time budget must also cover input, collision detection, game logic, GPU submission and display.
