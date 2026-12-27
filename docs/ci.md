# Pull request checks

The [CI workflow](../.github/workflows/ci.yml) runs on pull requests with
read-only repository contents access. Checkout credentials are discarded.
It uses no publishing secrets and requests no deployment permissions. The
[Pages workflow](../.github/workflows/deploy-demos.yml) handles demo releases
separately.

## Dart VM

Run these commands from the repository root with **Dart 3.4.3** (the minimum
in [pubspec.yaml](../pubspec.yaml)) and again with **stable Dart**. Use a fresh
checkout for each SDK so dependency resolution starts without a lockfile.
Keep the workflow matrix in sync with the package's SDK constraint.

```sh
dart pub get
dart analyze lib
dart analyze example
dart analyze test
dart analyze benchmark/runtime.dart
dart analyze benchmark/query.dart
dart analyze benchmark/numeric.dart
dart analyze benchmark/numeric_compare.dart
dart analyze benchmark/mixed.dart
dart analyze benchmark/compare.dart
dart test --platform vm
dart run example/dentity_example.dart
dart run example/safe_updates.dart
dart run example/packed_vectors.dart
```

The analyzer targets the package and standalone benchmarks directly because
the Flutter apps and peer benchmarks have separate dependency graphs.

## Local quality check

Run [Dallow](https://pub.dev/packages/dallow) from the package root after
resolving the apps and the [peer package](../benchmark/peers/dart/README.md).
It checks the whole tree for circular dependencies, complex functions
and duplicate code. This is a local check, separate from the CI workflow.

```sh
dart pub global activate dallow
dart pub global run dallow:dallow analyze . --format json
dart analyze --fatal-infos lib test example benchmark
```

The recorded review used Dallow 0.4.0 from source at revision `a91fd3e`.
To repeat it with a local checkout, run `dart pub get` in that checkout,
compile `bin/dallow.dart` with `dart compile exe`, then run the resulting
binary with `analyze . --format json` from the Dentity root.

## JavaScript and Flutter

The web job runs the Dart tests compiled to JavaScript under Node.js 24.
It checks the runtime independently of the VM. It does not test a browser UI.

```sh
dart pub get
dart test --platform node
```

Each Flutter app depends on Dentity via the parent directory and gets its own
job on stable Flutter. Run both from the repository root.

```sh
(cd asteroids_app && flutter pub get && flutter test --no-pub)
(cd benchmark_app && flutter pub get && flutter test --no-pub)
```

## Documentation and package contents

On stable Dart, generate the API reference outside the package and validate
the publish archive. The dry run checks the package without uploading it.

```sh
dart pub get
out=$(mktemp -d)
dart doc --output "$out/api"
dart pub publish --dry-run
```

## Benchmark diagnostics

The package job checks component lookups, a bound query and the packed
vector update. Reproduce the three JSON Lines files locally with stable Dart.

```sh
dart pub get
out=$(mktemp -d)
dart run benchmark/runtime.dart --smoke > "$out/runtime.jsonl"
dart run benchmark/query.dart --smoke > "$out/query.jsonl"
dart run benchmark/numeric.dart --smoke > "$out/numeric.jsonl"
cat "$out"/*.jsonl
```

Each path updates 100 movers with a fixed 8,333 µs step over 30 warmup and
240 measured steps. Churn replaces one mover per step. The regular
[benchmark checks](../benchmark/README.md) verify each slot and its position,
the stationary marker, population and world counters. CI also checks for three
rows in order in each file, each with 27,000 visits.

| Mode | Expected checksum |
| --- | ---: |
| Movement | 6171503130 |
| Statistics | 6171503130 |
| Churn | 45284785940 |

Download the `simulation-diagnostics` artifact from the Actions run within
seven days for the raw rows. Timings and over-budget counts are diagnostic
only. Runner contention and JIT warmup can change them. For performance
comparisons, follow the [native benchmark instructions](../benchmark/README.md#reproduce)
on a quiet machine.
