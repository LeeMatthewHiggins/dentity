# Dentity CLI

Generate a standalone movement system or compare two ways to move the same
entities. The CLI is available in this checkout. Hosted Dentity 2.0.0 can
run the generated Dart code but does not include the CLI.

## Run from the checkout

From the repository root, resolve dependencies and inspect the commands.

```sh
dart pub get
dart run bin/dentity.dart --help
dart run bin/dentity.dart describe --json
```

In a project that depends on a checkout containing the CLI, use
`dart run dentity:dentity describe --json`. The JSON lists commands, flags,
templates, defaults and input limits.

## Generate a starter in another project

Run `dart pub get` in the Dentity checkout first. Then, from a Dart project
with Dentity installed, replace `/path/to/dentity` with the checkout path.

```sh
dart /path/to/dentity/bin/dentity.dart generate --template motion --output bin/ships.dart --json
dart run bin/ships.dart
```

The file imports the project's own Dentity dependency. Generation creates
missing parent directories and returns `template` and `output` in JSON mode.
Choose a fresh `.dart` path. Use `--force` to replace an existing regular
file. A symbolic link at the destination is always rejected.

## Compare two simulations

Run these commands in the checkout. The `motion` template uses a `query2`
callback. The `packed` template uses `packedQuery2` and `addScaled`.

```sh
dart run bin/dentity.dart simulate --template motion --entities 4 --steps 4 --json
dart run bin/dentity.dart simulate --template packed --entities 4 --steps 4 --json
```

```json
{"template":"motion","entities":4,"steps":4,"stepMs":250,"visits":16,"sumX":22.0,"sumY":-8.0,"liveAfterCleanup":4}
```

Both paths run the same simulation and differ only in the `template` field.
Mover `i` starts at `(i, 0)` with velocity `(4, -2)` units per second. Each
250 ms step adds `(1, -0.5)`. A stationary beacon has no velocity. The
simulation checks it stayed still, deletes it and flushes the queue before
summing the remaining positions. Each generated starter prints the default
result for its template.

| Option | Default | Allowed |
| --- | ---: | ---: |
| `--entities` | 4 movers | 1 to 100,000 |
| `--steps` | 4 steps | 1 to 10,000 |

The product cannot exceed 10,000,000 visits. Use these results to check
correctness. For timings, see the [benchmark guide](../benchmark/README.md).

With `--json`, success writes one JSON object to stdout. Failure leaves
stdout empty and writes an object with `error` and `exitCode` to stderr.
The process exits with 64 for invalid arguments or 1 for file and runtime
errors.
