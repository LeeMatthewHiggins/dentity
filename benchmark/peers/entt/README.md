# Native EnTT comparison

From the Dentity repository root, use Bash, curl, shasum and a C++20 Clang toolchain.

```sh
out=$(mktemp -d)
exe=$(bash benchmark/peers/entt/build.sh "$out")
"$exe" > "$out/view-a.jsonl"
"$exe" --reverse > "$out/view-b.jsonl"
"$exe" --group > "$out/group-a.jsonl"
"$exe" --group --reverse > "$out/group-b.jsonl"
```

The build script downloads the official [EnTT v4.0.0](https://github.com/skypjack/entt/releases/tag/v4.0.0)
single header into the output directory and verifies its pinned SHA-256 before
compilation. Reuse the directory to rebuild offline. It runs Clang with
`-std=c++20 -O3 -DNDEBUG -ffp-contract=off` to keep multiplication and addition
separate for comparison with Dart.

The four JSON lines per run match [runtime.dart](../../runtime.dart) for
movement and churn with 10,000 and 100,000 movers. The statistics case is
specific to Dentity. Each mover integrates double-precision position and
velocity over 30 warmup and 240 timed steps of 8,333 µs each. In churn, every
step destroys a rotating 1% batch and respawns those slots before integration.
EnTT applies these edits immediately. Dentity uses its entity queues.

- `enttView` uses a cached `registry.view<Position, Velocity>()` join.
- `enttGroup` uses a full-owning `registry.group<Position, Velocity>()`. It
  controls component order and pays for group maintenance during timed churn.

Each run excludes initial population, query setup and validation from timing.
Validation after warmup and sampling checks the stationary marker, total visits,
unique live IDs and each slot's expected position, regardless of storage order.
For the same mode and mover count, compare `visits` and `checksum` with Dentity
before comparing timings. Percentiles use nearest rank. `over120Hz` counts
simulation steps exceeding 1/120 second. Rendering and input are outside this
test. The results include differences in language, compiler and memory layout.

## Damage and filtering

Use `bash benchmark/peers/entt/build.sh "$out" queries` to compile the
second workload. Run `"$out/queries" view --smoke` and
`"$out/queries" group --smoke` for the 100-ship checks. The full
[query comparison](../../QUERIES.md) pairs the native runs with Dart
and validates positions in the result matrix, visit counts and checksums.
