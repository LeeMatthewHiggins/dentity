# Historical comparison at PR #10

This page records the first runtime review. For current results see the
[benchmark guide](README.md). To reproduce this earlier comparison, use
commit `7705a9e` as the working checkout.

[The runtime harness](runtime.dart) runs the same movement system on commit `bfbe635` and the reviewed checkout. [The query variant](query.dart) changes how the system looks up position and velocity. It binds a `Query2` once per world. Both use the same integration function, preallocated contiguous component lists and an extra position-only entity that must stay out of the velocity query.

Each case starts with a fresh world and 10,000 or 100,000 movers. After loading and flushing the initial population it runs 30 warmup steps and times 240 steps at a fixed simulation delta of 8,333 µs. Three cases exercise movement and structural changes.

- **Movement** updates both coordinates of every mover from velocity.
- **Statistics** repeats movement with world statistics enabled.
- **Churn** replaces 1% of movers in slot order before each movement step. Timing includes deletion, queue flush, creation and movement. Every slot is replaced once per 100 steps. Statistics are disabled.

The harness checks the visit count, world time, frame counter, live population, marker, unique IDs and every surviving position against its predicted value after warmup and after measurement. The checks run outside the timed sections and remain active in release builds. A failed check terminates the run. JSON lines include a position checksum and nearest-rank percentiles. `over120Hz` counts steps exceeding 1/120 second. These are elapsed CPU-side simulation times including any scheduling or garbage collection pauses. They exclude input, collisions, rendering and display presentation.

## Measurements

**Moving 100,000 entities with the reusable query took 0.99–1.34 ms per step, a 36–48% reduction in median time across four paired passes.** The indexed implementation with the original API was faster on three of the four passes. All movement steps met the 8.33 ms budget. Replacing entities during movement caused occasional overruns. These measurements cover simulation only.

Apple M3 Pro, macOS 15.6 arm64, Dart 3.12.2, native AOT. Each cell shows the **range of four run medians** in milliseconds per simulation step. We alternated forward and reverse order twice. The [JSONL results](results/) contain 72 case summaries. Across 17,280 measured steps all twelve runs matched on workload, visits and position checksums.

| Movers | Workload | Before (`bfbe635`) | Indexed (`getComponent`) | Indexed (`query2`) |
| ---: | --- | ---: | ---: | ---: |
| 10,000 | Movement | 0.192–0.206 | 0.170–0.178 | 0.097–0.106 |
| 10,000 | Statistics | 0.243–0.251 | 0.171–0.179 | 0.096–0.102 |
| 10,000 | Churn | 0.292–0.328 | 0.302–0.342 | 0.226–0.254 |
| 100,000 | Movement | 1.895–2.094 | 1.752–2.186 | 0.987–1.339 |
| 100,000 | Statistics | 2.425–2.665 | 1.753–1.975 | 0.990–1.129 |
| 100,000 | Churn | 3.322–3.967 | 3.206–3.973 | 2.464–3.222 |

Only the 100,000-mover churn workload exceeded the 120 Hz budget. Each run replaced 1,000 entities per step. Slower results in the second pair affected all three versions. The original API regressed on three of four 10,000-mover churn passes, by up to 0.016 ms. For a frequently updated pair of components, the typed query had the lowest median in every matched case.

| 100,000 movers with churn | p95 range (ms) | Worst step (ms) | Steps over 8.33 ms out of 960 |
| --- | ---: | ---: | ---: |
| Before | 4.613–5.560 | 14.340 | 8 |
| Indexed (`getComponent`) | 3.853–5.197 | 10.127 | 2 |
| Indexed (`query2`) | 2.949–4.581 | 9.075 | 3 |

### Earlier implementation

The [first comparison](results/initial/) exposed a churn regression with the original calls. At 100,000 movers, median churn rose from 3.304 / 3.367 ms to 3.406 / 3.416 ms and over-budget steps rose from four to six. The query reduced the median but still had four over-budget steps. The PR #10 implementation indexes live archetypes by entity ID and uses typed links to preserve sparse list order. We ran both baseline and candidate again with the same workload for the table above.

## Reproduce

From the Dentity repository root with Dart on the path, use the same SDK for both revisions. Compile the current harness against a clean source snapshot of the original version. Keep the machine idle during the twelve runs. Each second pass reverses both executable and workload order.

```sh
set -e
out=$(mktemp -d)
mkdir -p "$out/base/benchmark"
git archive bfbe635 lib pubspec.yaml | tar -x -C "$out/base"
cp benchmark/runtime.dart "$out/base/benchmark/"
(cd "$out/base" && dart pub get && dart compile exe benchmark/runtime.dart -o "$out/before")
dart pub get
dart compile exe benchmark/runtime.dart -o "$out/after"
dart compile exe benchmark/query.dart -o "$out/query"
for pass in a b c d; do
  case "$pass" in
    a|c) for name in before after query; do
      "$out/$name" > "$out/$name-$pass.jsonl"
    done ;;
    b|d) for name in query after before; do
      "$out/$name" --reverse > "$out/$name-$pass.jsonl"
    done ;;
  esac
done
echo "$out"
```

For each combination of mode and mover count, all twelve rows should have the same `visits`, `checksum`, `stepUs`, `replacedPerStep`, `warmup` and `samples`. Each file should contain six rows.

## Interpreting the Flutter benchmarks

The [basic benchmark methods](../benchmark_app/lib/benchmarks.dart) time a different workload. The creation, removal and recycling cases now commit the queued operations inside the timed section. Processing excludes initial entity creation. The statistics overhead case uses the requested repetition count and resets counters after warmup. The mixed workload flushes structural changes before counting system visits.

The Flutter app's [scenario suite](../benchmark_app/lib/realistic_scenarios.dart) includes the initial creation flush and estimates operations from the initial population, which can change during play. Its view cache hit rate is an estimate. Use the fixed-population harness above to compare the same number of motion updates across revisions.
