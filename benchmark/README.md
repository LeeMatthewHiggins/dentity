# Dentity simulation benchmarks

Start with [typed queries, dense groups and EnTT](QUERIES.md) for the
current checkout. It covers two through five components, tag exclusions,
sparse matches and membership changes.

For the previous run, see [bulk entity replacement and EnTT](LIFECYCLE.md).
It compares ordinary creation, manual component reuse and reusable batches
against Dentity 2.0.0. The [packed movement study](NUMERIC.md) covers the
changes that led to 2.0.0.

## Previous implementation at `c5330ab`

The measurements and source comparisons below describe that revision.
Use a checkout of `c5330ab` to reproduce its controls.

**For movement, bind a typed pair once per world.** With 100,000 entities
on this Mac, a step took 0.47–0.49 ms with the updated `query2` and
1.61–1.63 ms with two `getComponent` lookups per entity. Replacing 1,000
entities per step raised the typed query's median to 1.78–1.85 ms.

These are elapsed simulation times. A 120 Hz display leaves 8.33 ms for a
whole frame, including input, physics, rendering and presentation. The
benchmarks below measure only the listed systems and structural changes.

[Reproduce](#reproduce) · [Desktop data](results/ecs/desktop.jsonl) ·
[Android probe](mobile/README.md) · [Allocation probe](ALLOCATIONS.md) ·
[Earlier review](HISTORY.md)

## Matching the workloads

[Movement](runtime.dart) integrates two double coordinates with a fixed
8,333 µs simulation delta. The [typed pair](query.dart) binds both columns
once. A stationary marker has a position and no velocity. Each case starts
fresh with 10,000 or 100,000 movers, warms up for 30 steps and times 240.
The churn case destroys a rotating 1% batch, commits removals and replaces
those movers before integration. All of this work is timed.

Every executable checks visits, unique live entities, slot ownership,
the marker and final positions outside the timed section. The
[comparison runner](compare.dart) also compares workloads and checksums
across implementations. Dentity separately measures statistics overhead.
At 100,000 movers, the updated typed pair with statistics took 0.512–0.520 ms
per step. Neither statistics nor the mixed workload is part of the peer ranking.

## Desktop results at 100,000 movers

Apple M3 Pro, macOS 15.6 arm64, Dart 3.12.2 native AOT, Apple Clang 17
with C++20 and `-O3`. PR #10 refers to commit `7705a9e`. Each range shows
two individual run medians in milliseconds. The second pass reverses
executable and workload order. Shorter times are better.

| Library and query | Movement | Replace 1% and move |
| --- | ---: | ---: |
| Dentity PR #10, typed pair | 0.972–0.992 | 2.548–2.661 |
| Dentity, integer lookup | 1.614–1.628 | 2.880–2.894 |
| Dentity, typed pair | 0.467–0.485 | 1.776–1.852 |
| Dartemis 0.10.1, cached mappers | 1.022–1.083 | 4.434–4.513 |
| ECSly 0.1.0, object chunks | 1.046–1.071 | 1.563–1.566 |
| TECS 1.0.12, queryEach | 1.848–1.993 | 470.647–482.496 |
| EnTT 4.0.0, view | 0.122–0.126 | 0.154–0.162 |
| EnTT 4.0.0, owning group | 0.062 | 0.114–0.115 |

The updated pair reduced the median movement time by 50–53% and the
replacement workload by about 30% against the previous pair. All 480
updated movement and 480 replacement steps finished inside 8.33 ms.
ECSly was faster during replacement. EnTT was fastest in both cases.
Its owning group packs both columns and maintains that layout during
edits. Dentity uses object references, ordered buckets and structural
queues. These results include the different storage models and runtimes.

See the [Dart peer implementations](peers/dart/README.md) and the
[EnTT build and workload](peers/entt/README.md). The Dart peers are
isolated from Dentity's dependency graph. ECSly 0.1.0 is the compatible
object API tested with this SDK. TECS shifts column entries for each
removed row. Its [long-running measurements](results/ecs/tecs.jsonl)
were collected separately in both orders while other checks ran. Treat
their tail timings as diagnostics.

## Four systems and mixed archetypes

[The mixed workload](mixed.dart) uses two contiguous columns plus sparse
tags. One system moves entities and three query different subsets. Every
step replaces 1% of entities, removes the previous temporary tag and marks
a different 1%. Every twentieth step adds an extra tag to that set for one
tick, creating a burst of new combinations. The harness checks membership,
slot ownership, positions, tag visits, sparse counts and a checksum after
20 warmup steps and again after 100 measured steps.

Tables show 100,000 movers. Ranges are the two run values in milliseconds.
Percentiles use the nearest rank within each run. Worst and missed-budget
counts cover both runs. The raw files include 10,000 movers as well.

| Registered types | Build | Median | p95 | p99 | Worst | Over 8.33 ms |
| ---: | --- | ---: | ---: | ---: | ---: | ---: |
| 8 | PR #10 | 7.388–7.444 | 9.150–9.967 | 11.710–13.522 | 14.199 | 32 / 200 |
| 8 | Updated | 4.704–4.745 | 5.582–5.879 | 8.255–8.467 | 9.297 | 3 / 200 |
| 32 | PR #10 | 8.345–8.484 | 10.209–10.504 | 11.790–12.149 | 13.840 | 107 / 200 |
| 32 | Updated | 6.307–6.422 | 7.679–7.900 | 7.887–8.380 | 9.803 | 2 / 200 |
| 128 | PR #10 | 10.060–10.656 | 12.266–12.713 | 13.393–13.680 | 15.945 | 200 / 200 |
| 128 | Updated | 5.710–6.191 | 7.059–7.251 | 7.627–7.649 | 9.034 | 1 / 200 |

With 128 registered types the number of over-budget steps fell from
200 to one. The updated build still had a 9.034 ms worst step. Type count
alone cannot predict performance. Bucket sizes, entity order and memory
access patterns also change with the number of lanes.

### Which changes helped

The [first trial](results/ecs/trials.jsonl) iterated matching buckets directly. It took 0.75–0.77 ms
for uniform movement. Replacing each bucket's ID set with a pair of
per-slot links brought that to 0.51–0.55 ms and preserved insertion order.
An extra callback through `EntityView.forEach` raised the median to
0.63–0.66 ms, so the final query keeps the direct loop. These were
exploratory runs during development. The data labels are `buckets` for
the direct loop, `links` for ordered links, `direct` for indexed bucket
references and cached columns, and `visit` for the additional callback.
The last variant also changed the component lookup path. These stages
are historical measurements, so use the final paired runs for comparisons.

A second [controlled comparison](results/ecs/controls.jsonl) disables one
optimization at a time in an otherwise identical mixed build. The first
control rechecks every old bucket each time a new one appears. The second
calls `removeAllComponents` on deletion. The final build visits only new
buckets when refreshing a query and caches occupied columns in registration
order on first deletion from a bucket.

| Registered types | Build | Median | p95 | p99 | Worst | Over 8.33 ms |
| ---: | --- | ---: | ---: | ---: | ---: | ---: |
| 128 | Rescan previous buckets | 5.953–6.029 | 7.244–7.333 | 8.802–9.681 | 11.051 | 4 / 200 |
| 128 | Clear every column | 8.123–8.780 | 9.925–9.935 | 10.927–11.919 | 13.092 | 122 / 200 |
| 128 | Both optimizations | 5.646–5.958 | 7.463–7.488 | 8.032–8.394 | 10.934 | 4 / 200 |

Clearing only occupied columns made the biggest difference here. Restoring
the full scan increased over-budget ticks from 4 to 122. Incremental matching
helped p99 in both passes. Its p95 was slightly worse and it did not reduce
the total number of over-budget steps in this control. Repeated runs of the
same build can differ, as the primary and control results show.

To reproduce these controls, make two temporary copies of the updated
package. In the first, clear `_matches` and reset `_bucketCount` to zero
whenever `_bucketCount != buckets.length` before the loop in
`_MatchingEntities._buckets`. In the second, replace the call to
`_componentManager._clearColumns(id, bucket._columns)` inside
`EntityManager._clear` with `_componentManager.removeAllComponents(id)`.
Compile [mixed.dart](mixed.dart) in both copies and the unmodified package.
Run them in that order, then in the opposite order with `--reverse`.

### Memory and reference checks

The separate VM allocation probe runs one 20-step burst cycle after
warmup. These are estimates of Dart heap allocations, in decimal MB,
with no collections during each measurement window. They exclude native
and external allocations. They do not measure AOT heap behavior.

| Types | MB per step, PR #10 | MB per step, updated | Objects per step, PR #10 | Objects per step, updated |
| ---: | ---: | ---: | ---: | ---: |
| 8 | 3.809 | 3.739 | 69,564 | 75,032 |
| 32 | 4.042 | 3.778 | 73,177 | 76,171 |
| 128 | 4.532 | 4.199 | 74,351 | 78,467 |

Total bytes fell while object counts rose. The VM results are in the
[baseline](results/ecs/allocations-pr10.jsonl) and
[updated](results/ecs/allocations-optimized.jsonl) files.

At 100,000 live slots, a checked reference added 1.23–1.24 ns per native
lookup. The VM retained about 24.11 bytes per slot when every entity had
a reference. The first capture lazily creates a table costing about
8 bytes per slot on this VM. Each captured lifetime then costs 16 bytes.
[Reference results](results/ecs/references.jsonl) include both AOT passes
and the separate post-collection heap sample.

## Android profile

The [Android data](results/ecs/android.jsonl) came from a Nothing A059P
running Android 17 on arm64, Flutter 3.44.4 profile and Dart 3.12.2.
The device was locked and dozing. Both builds ran in the same scratch app
with a fresh isolate per revision. These are **background measurements**.
Use an unlocked device with the app visible to estimate foreground
performance. No game scene was rendered.

| Registered types | Build | Median | p95 | p99 | Worst | Over 8.33 ms |
| ---: | --- | ---: | ---: | ---: | ---: | ---: |
| 8 | PR #10 | 116.004–116.321 | 132.277–133.577 | 139.693–147.193 | 175.932 | 200 / 200 |
| 8 | Updated | 91.700–95.776 | 105.338–110.952 | 131.579–131.909 | 147.833 | 200 / 200 |
| 32 | PR #10 | 138.374–140.275 | 150.135–154.726 | 153.008–168.184 | 176.067 | 200 / 200 |
| 32 | Updated | 108.443–111.921 | 118.269–119.344 | 121.348–122.251 | 124.054 | 200 / 200 |
| 128 | PR #10 | 169.184–172.467 | 187.913–190.200 | 193.748–204.781 | 208.827 | 200 / 200 |
| 128 | Updated | 104.438–106.136 | 116.939–117.024 | 119.764–122.912 | 136.655 | 200 / 200 |

## Reproduce

Use Bash on macOS with Dart, Git and Clang on the path. Start at the
repository root. Keep the machine idle during measurement. Use the same
SDK and workload source on each revision.

```bash
set -e
out=$(mktemp -d)
mkdir -p "$out/base/benchmark"
git archive 7705a9e lib pubspec.yaml | tar -x -C "$out/base"
cp benchmark/{runtime,query,mixed}.dart "$out/base/benchmark/"
dart pub get
(cd "$out/base" && dart pub get)
for caseName in runtime query mixed; do
  (cd "$out/base" && dart compile exe "benchmark/$caseName.dart" -o "$out/pr10-$caseName")
  dart compile exe "benchmark/$caseName.dart" -o "$out/optimized-$caseName"
done
(
  cd benchmark/peers/dart
  dart pub get --enforce-lockfile
  for peer in dartemis ecsly tecs; do
    dart compile exe "bin/$peer.dart" -o "$out/$peer"
  done
)
exe=$(bash benchmark/peers/entt/build.sh "$out/entt-build")
cp "$exe" "$out/entt"
dart run benchmark/compare.dart "$out" > "$out/desktop.jsonl"
echo "$out"
```

Add `--tecs` after the output directory argument to include TECS in both
passes. Allow several additional minutes. For a quick correctness check
use `dart run benchmark/query.dart --smoke`. Test Android with the
[profile instructions](mobile/README.md). Run the
[allocation and lifetime probes](ALLOCATIONS.md) separately.

## Flutter app measurements

The [interactive app](../benchmark_app/lib/benchmarks.dart) times creation,
removal and recycling through queue commit. It excludes initial population
from processing. The [scenario suite](../benchmark_app/lib/realistic_scenarios.dart)
includes initial creation and estimates operations from the starting
population. Its view cache hit rate is an estimate. Use the native harness
for fixed workloads and a separate game profile for rendering.
