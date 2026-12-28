# Ordered queries and dense groups

For independent movement with 100,000 entities, `group2` took 0.2890 ms
per step compared with 0.3533 ms for `query2`. With 1,000 replacements
per step the dense index cost more to maintain. For frequent respawns,
the ordered query with a reusable batch had substantially lower p99
latency than a dense group with the same batch.

These are CPU timings on an Apple M3 Pro, macOS arm64, Dart 3.12.2 AOT
and Apple Clang 17 with EnTT 4.0.0. The results exclude rendering, input
and first population. Each cell is the median of four run percentiles in
milliseconds. A run has 30 warmup and 240 measured steps.

## Motion and replacement

| 100,000 movers | Motion p50 | Replace 1% and move p50 | Replacement p99 |
| --- | ---: | ---: | ---: |
| Lifecycle branch `6f26d81` | 0.3509 | 0.5540 | 1.6140 |
| Lifecycle branch with batch | 0.3882 | 0.4458 | 0.6661 |
| Ordered | 0.3533 | 0.5685 | 1.8445 |
| Ordered with batch | 0.3885 | 0.4502 | 0.6940 |
| Dense | 0.2890 | 0.5886 | 2.3154 |
| Dense with batch | 0.4631 | 0.4464 | 1.1820 |
| EnTT view | 0.1236 | 0.1541 | 0.1789 |
| EnTT owning group | 0.0631 | 0.1169 | 0.1336 |

The [movement kernel](runtime.dart) verifies every slot after warmup
and sampling. The dense group keeps extra references to Dart objects.
EnTT owns and rearranges the component storage itself. The comparison
includes runtime and storage differences. For uniform vector operations,
also consider [packed movement](LIFECYCLE.md).

Direct link traversal and a contiguous-ID shortcut gave inconsistent
gains in exploratory runs. The ordered loop retains its iterator. The
new implementation caches one repeated mask transition per direction
per archetype. Trials with rotating tag edits showed mixed results across
widths. The numbers below include the cache and exclude change tracking.

To rerun pairs, use a full checkout containing `6f26d81`. For an offline
build, supply `DENTITY_ENTT_CACHE` as described below.

```sh
dart pub get
pairs=$(bash benchmark/build_groups.sh)
dart benchmark/group_compare.dart "$pairs" > "$pairs/pairs-1.jsonl"
dart benchmark/group_compare.dart "$pairs" > "$pairs/pairs-2.jsonl"
```

## Ship damage

The typed groups reduced median time for all three dense workloads.
Ordered queries were quicker for three-component updates with 1,000
tag edits. The manual column loop uses the earlier API on the current
runtime. Each result includes the work to check eligibility and apply
damage. Dense setup happens during warmup.

Median p50Ms across 4 runs at 100,000 entities

| Components | Mode | manual | query | group | enttView | enttGroup |
| ---: | --- | ---: | ---: | ---: | ---: | ---: |
| 3 | dense | 1.5894 | 0.7545 | 0.4391 | 0.1804 | 0.0925 |
| 3 | sparse | 0.1725 | 0.0509 | 0.0361 | 0.0260 | 0.0083 |
| 3 | excluded | 1.6993 | 0.2612 | 0.2380 | 0.1764 | 0.0462 |
| 3 | edits | 1.5513 | 0.3863 | 0.4219 | 0.1823 | 0.0644 |
| 4 | dense | 2.1190 | 0.5458 | 0.3616 | 0.2530 | 0.1217 |
| 4 | sparse | 0.2415 | 0.0650 | 0.0444 | 0.0379 | 0.0109 |
| 4 | excluded | 2.3235 | 0.4863 | 0.3457 | 0.2328 | 0.0608 |
| 4 | edits | 2.1844 | 0.5606 | 0.5228 | 0.2385 | 0.0835 |
| 5 | dense | 2.7316 | 0.6838 | 0.5541 | 0.3367 | 0.1533 |
| 5 | sparse | 0.3112 | 0.0795 | 0.0503 | 0.0501 | 0.0137 |
| 5 | excluded | 2.5561 | 0.5825 | 0.4057 | 0.3040 | 0.0766 |
| 5 | edits | 2.4351 | 0.7183 | 0.7104 | 0.3066 | 0.1034 |

[All four paired runs and damage samples](results/queries/) include
p95, p99 and maximum times.

## Reproduce the query comparison

From the Dentity repository root, use Dart and the [EnTT build prerequisites](peers/entt/README.md). Set `DENTITY_ENTT_CACHE` to an existing build directory containing `entt/entt.hpp` for an offline build.

```sh
dart pub get
out=$(bash benchmark/build_queries.sh)
dart benchmark/queries_compare.dart "$out" --smoke > "$out/smoke.jsonl"
dart benchmark/queries_compare.dart "$out" > "$out/timings-1.jsonl"
dart benchmark/queries_compare.dart "$out" > "$out/timings-2.jsonl"
dart benchmark/queries_compare.dart --report "$out"/timings-*.jsonl
```

The smoke check runs 100 ships once in forward order. Each full invocation runs 100,000 ships in forward and reverse order, reversing both the executables and their workloads. The report gives the median of each run's 50th, 95th and 99th percentiles in milliseconds per simulation step. Each run uses 30 warmup and 240 measured steps.

A hit reduces hull strength by the hit power minus armour. Four-component cases add a boost to the hit and five-component cases subtract shielding. All inputs vary by ship. We time iteration, field writes and any membership edits. Setup, validation, system scheduling and rendering are outside the timed loop.

| Mode | Eligible ships out of 100,000 | Membership changes per step |
| --- | ---: | --- |
| Dense | 100,000 | None |
| Sparse | 10,000 | None. Every tenth ship has armour |
| Excluded | 50,000 | None. Every other ship starts disabled |
| Edits | 50,000 | Toggle the disabled tag for a rotating block of 1,000 ships before applying damage |

The manual Dentity loop caches a committed view and typed columns, checking the disabled tag per row for the two exclusion cases. The typed queries and groups exclude disabled ships at the query level. All Dentity variants use the same build and `WorldBuilder` registrations. The EnTT controls use cached views and full-owning groups. Membership edits take effect immediately in both implementations. No systems run during this benchmark.

Both [Dart](queries.dart) and [C++](peers/entt/queries.cpp) independently check every ship's hull and disabled state after warmup and after sampling. The [runner](queries_compare.dart) verifies visit totals, slot-weighted hull checksums, workload order and toolchain consistency before reporting timings.
