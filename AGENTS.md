# Working on Dentity

Start with the [usage guide](README.md) and [Dentity skill](skills/dentity/SKILL.md). The root is a pure Dart package with a minimum SDK of 3.4.3. The Flutter apps in `asteroids_app/` and `benchmark_app/` each consume it through a path dependency.

- Use `package:dentity/dentity.dart` in examples and starter code. Distinguish hosted 2.0.0 from checkout features when changing docs or samples.
- Read the [update rules](docs/lifecycle.md) before editing entity queues, storage or queries. Change generated queries in `tool/generate_queries.dart`, then run `dart tool/generate_queries.dart` to refresh `lib/src/world/queries.g.dart`.
- Keep the [CLI](docs/cli.md) and generated starters in sync. The generator reads the same Dart parts under `bin/src/` that the simulator runs. Exercise both templates with `dart test test/cli_test.dart`.
- Run `dart pub get` at the root. Check changed code with `dart analyze` for each of `lib`, `bin`, `example`, `test` and `tool`, `dart test --platform vm` and `dallow analyze .`. For runtime changes also run `dart test --platform node`. Run Flutter tests inside affected apps. See [CI checks](docs/ci.md) for SDKs and setup.
- For performance work, follow the [benchmark guide](benchmark/README.md). Match workload, hardware and build mode. Verify visits, membership and final positions before comparing timings. Report simulation time separately from rendered frames.
