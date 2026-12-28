# Reusing entities and component storage

Measured on the lifecycle branch at `6f26d81`. See [the next comparison](QUERIES.md) for typed groups and exclusions.

For 100,000 movers with 1,000 replacements per step, a reusable batch took
**0.223 ms** compared with **0.648 ms** in Dentity 2.0.0. The existing
`createEntity` path also improved to **0.244 ms** with fresh components.
Choose a batch for frequent turnover when you can keep the objects alive
and reset them between uses. See the [projectile example](../example/reusable_batch.dart).

## Timing

These are CPU simulation times on an Apple M3 Pro running macOS 15.6
arm64. Dart 3.12.2 used native AOT. The C++ comparison used EnTT 4.0.0
and Apple Clang 17 with `-O3 -DNDEBUG -ffp-contract=off`.
The measurements exclude rendering, input, startup and initial population.

All columns show milliseconds per step. The first column measures motion
alone. The other columns include removing 1%, reinitializing those slots
and moving the full population. Each number is the median of the named
percentile across four runs, with 30 warmup and 240 measured steps per run.

| 100,000 movers | Motion p50 | With replacement p50 | p95 | p99 |
| --- | ---: | ---: | ---: | ---: |
| Dentity 2.0.0, object query | 0.3511 | 1.1174 | 1.8306 | 2.6311 |
| Updated object query | 0.3479 | 0.5781 | 1.3854 | 1.8363 |
| Object query with batch | 0.3868 | 0.4467 | 0.5553 | 0.6944 |
| Dentity 2.0.0, packed | 0.0737 | 0.6480 | 0.6973 | 1.0384 |
| Updated packed, fresh components | 0.0756 | 0.2438 | 0.2679 | 2.6977 |
| Packed, reuse components with scalar commands | 0.0747 | 0.2331 | 0.2678 | 0.4305 |
| Packed with batch | 0.0742 | 0.2232 | 0.2466 | 0.2585 |
| EnTT view | 0.1222 | 0.1543 | 0.1696 | 0.1775 |
| EnTT owning group | 0.0624 | 0.1142 | 0.1258 | 0.1336 |

The packed batch took **1.45×** the EnTT view time and **1.95×** the
owning group time with replacement. Movement alone stayed close to the
previous packed implementation. The packed operation is specialized for
vector addition. The EnTT view and group run the arithmetic through
general iteration APIs. EnTT edits the registry immediately while Dentity
queues edits and commits them at defined boundaries.

The worst packed batch step with replacement was 0.6563 ms. All 960 such
steps stayed under 8.33 ms. This measures simulation headroom only. The
object batch had a higher movement-only median, and fresh packed components
had a worse replacement p99 than the release. For a stable population,
ordinary initialization avoids the retained pool and its extra storage.

At 10,000 movers with 100 replacements, the packed median changed from
0.0628 ms to 0.0181 ms with batching. The view took 0.0153 ms and the
owning group took 0.0119 ms.

## What changed

1. The queue now stores a small class holding the component list and
   layout. An early trial that kept the old Dart record reduced allocations
   with little effect on timing. Replacing the record cut the cost of
   writing to the typed pending table in this AOT workload.
2. The manager binds a repeated layout's ordered columns once. Component
   listeners and custom managers keep their existing write paths.
3. Manual reuse holds on to the components and input lists but still calls
   `createEntity` per row. That method snapshots the input list on every
   call. The batch makes a single unmodifiable snapshot per row and queues
   the same row again on future lifetimes.
4. The batch owns its templates. The manager tracks a small ID holder
   per active batch row, so deleting an entity through a separate ID or
   reference also frees its row. A delayed command should use `EntityRef`.
   Keeping a component reference across a respawn exposes the reused object.

## Allocation and memory trade-off

Dart VM JIT measurements in fresh isolates, averaged across both population
orders. After 120 warmup steps the probe forces collection, reads heap
usage and samples 100 steps. Each sample replaces every mover once. The
probe rejects any collection within the measured window and verifies the
same positions, marker and visits after the sample.

| 100,000 movers | Bytes allocated per step | Objects per step | Warm heap, decimal MB |
| --- | ---: | ---: | ---: |
| Dentity 2.0.0, object query | 228,343 | 6,061 | 20.24 |
| Updated object query | 196,317 | 5,061 | 20.29 |
| Object query with batch | 4,369 | 61 | 31.31 |
| Dentity 2.0.0, packed | 261,219 | 6,092 | 26.77 |
| Updated packed, fresh components | 229,103 | 5,091 | 26.83 |
| Packed, manual reuse | 85,264 | 2,093 | 35.69 |
| Packed with batch | 5,181 | 91 | 37.85 |

Packed batch allocation traffic fell **98.0%**. The warmed Dart heap grew
by about **11.1 MB** against the release. The measured batch allocated
zero new position, velocity, spawn, layout, batch row or slot objects.
At 100 replacements per step the packed batch averaged 109 objects, and
at 1,000 it averaged 91. Totals include VM and probe activity, lists and
per-step work. Cold setup, growing storage, edits, observers and explicit
reference captures can still allocate. These figures exclude external
buffers and do not measure AOT heap usage or process resident memory.

## Reproduce

Use a full checkout with [Dentity 2.0.0 at 21abedd](https://github.com/LeeMatthewHiggins/dentity/commit/21abedd55f9091baed72051324ec47e0c8edf786)
in its history. Run from the root on an idle machine. For an offline
[EnTT build](peers/entt/README.md), point `DENTITY_ENTT_CACHE` at a
directory containing `entt/entt.hpp`.

```sh
dart pub get
out=$(bash benchmark/build_lifecycle.sh)
dart benchmark/lifecycle_compare.dart "$out" > "$out/timings-1.jsonl"
dart benchmark/lifecycle_compare.dart "$out" > "$out/timings-2.jsonl"
```

Each invocation runs the binaries sequentially in forward and reverse
order and reverses the workloads too. The [runner](lifecycle_compare.dart)
validates every row against the existing numeric benchmark checksums and
visit counts before writing results. Each program also verifies individual
positions, the mapping from logical slots to entity IDs, the population
and a stationary marker. The fixed delta is 8,333 microseconds. Every
replacement resets both coordinates and both velocity fields inside the
timed step. Statistics-enabled cases are recorded separately.

For allocations, define the shell function in [ALLOCATIONS.md](ALLOCATIONS.md)
and use the output directory from the build above.

```sh
for order in '' --reverse; do
  for method in packed query2; do
    (cd "$out/baseline-src" &&
      profile_dentity_allocations benchmark/lifecycle_allocations.dart "$method" $order)
  done
done > "$out/baseline-allocations.jsonl"

for order in '' --reverse; do
  for method in packed packedReuse packedBatch query2 query2Batch; do
    profile_dentity_allocations benchmark/lifecycle_allocations.dart "$method" $order
  done
done > "$out/allocations.jsonl"
```

Class counts cover the entire sample. They use the VM service's class names
and can vary across SDK versions. The totals per step divide the deltas by
the sample count. The allocation probe independently checks the final
checksum after 220 ticks, 35,278,347,489,215 for 100,000 movers.

[Timing pair 1](results/lifecycle/timings-1.jsonl) ·
[Timing pair 2](results/lifecycle/timings-2.jsonl) ·
[Release allocations](results/lifecycle/baseline-allocations.jsonl) ·
[Current allocations](results/lifecycle/allocations.jsonl)
