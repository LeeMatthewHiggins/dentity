---
name: dentity
description: Build, debug or profile Dart and Flutter entity component systems using Dentity. Use for Dentity world setup, query selection, packed movement, entity lifetimes, saves and the Dentity CLI.
---

# Dentity

## Check the installed API

Find the consuming project's resolved Dentity source in `.dart_tool/package_config.json`. Check the lockfile and the exports of `package:dentity/dentity.dart`. A checkout can carry changes beyond the version in its pubspec. Hosted 2.0.0 supports `query2`, packed vectors and `EntityRef`. Check for the CLI, batches, larger queries, exclusions, groups and change tracking before using them.

If the checkout is available, run `dart pub get` there. From the consuming project, use `dart /path/to/dentity/bin/dentity.dart describe --json` to discover commands. Use `generate --template motion --output bin/motion.dart` for a standalone starter or `simulate --template packed --entities 100 --steps 4 --json` for a deterministic check. Use a fresh output path. The generated source imports the consumer's Dentity dependency. The CLI runs its own checkout. See `docs/cli.md` in the repository.

## Build an update loop

- Register each concrete component type once, including tags used in filters. Use `World.create` for default columns and `WorldBuilder` for per-type storage. Give each world fresh systems and stores. Copy nested mutable data in `clone`.
- Bind `late final movers = world.query2<Position, Velocity>();` inside a `System`. The callback receives the ID followed by the components in type order. Cache queries per world. For uniform 2D motion, register both `Vector2Component` subclasses with `PackedVector2List`, then use `packedQuery2` and `addScaled(seconds)`. Give each slot a separate vector.
- Advance `world.process(delta: fixedStep)` from the simulation clock. In Flutter, keep simulation updates outside widget builds and paint callbacks.
- When available, use ordered queries for order-sensitive work and dense groups for independent updates. Removal can change group order. A change tracker needs `markChanged` after direct field edits. Drain each consumer's tracker after the step and dispose it on teardown.

## Check what survives each step

- Creation reserves an ID. Processing commits queued spawns before the first system. To inspect existing membership without a flush, use `committedView` or pass `autoFlush: false` when binding a query.
- Field edits take effect immediately. Systems commit membership edits and deletions at system boundaries. Spawns during a system wait for a creation drain. Outside a system, wrap membership edits during traversal in `world.edit`. Use `flushEntityQueues()` outside these callbacks to commit creations and deletions without advancing time.
- IDs can be reused. For delayed work, capture `world.ref(id)` and recheck `ref.read<T>(world)` after an await. Use application keys and `VersionedWorldCodec` for linked saves. Rebuild a failed world from known good state. See `docs/lifecycle.md` and `docs/versioned-saves.md` in the checkout.

Test a matching entity and a nonmatching one at a fixed delta. For lifecycle changes, test queued visibility, deletion and ID reuse. Compare visits and final state before timing variants. Use the checkout's `benchmark/README.md` for CPU measurements and measure Flutter frame presentation separately.
