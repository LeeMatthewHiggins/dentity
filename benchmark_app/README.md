# Dentity workload explorer

Run four ECS workloads in Flutter, export the results to JSON and compare
them with an earlier run. This app depends on Dentity through `path: ..`,
so it uses the library in the parent directory.

[Open the deployed demo](https://leematthewhiggins.github.io/dentity/benchmark/)
or run the local version from this directory.

```sh
flutter pub get
flutter test
flutter run --profile -d macos
```

For an interactive web preview, use `flutter run -d chrome`. Compare runs
only on the same device, platform and build mode.

## Compare a change

1. Select **Run All Benchmarks** and wait for all four scenarios to finish.
2. Select **Save to File**. Include the revision and device in the filename.
3. Rebuild with the change and run the same suite again.
4. Select **Load Baseline** and open the first JSON file to compare results.

| Scenario | Starting population | Work |
| --- | ---: | --- |
| Space Shooter | 61,000 | Bullets, enemies and particles |
| RTS Units | 5,100 | Units and buildings |
| Archetype Chaos | 10,000 | Changes to component combinations |
| Status Effects | 1,000 | Adding, updating and expiring effects |

Each [scenario](lib/realistic_scenarios.dart) runs 120 simulation steps.
Elapsed time includes the initial creation flush. Populations can change,
so operations based on starting counts and view cache hit rates are estimates.
The [basic benchmark methods](lib/benchmarks.dart) have separate tests for
what is included in each timer.

For repeatable per-step percentiles, checksums, peer comparisons and
Android profiling, use the [native benchmark guide](../benchmark/README.md).
The native command produces JSON Lines. The app's baseline picker expects
the JSON document exported by this app.
