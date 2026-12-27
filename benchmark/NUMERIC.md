# Packed movement and entity replacement

**Use ordinary components for custom logic.** For many objects following the
same linear update, the [ship example](../example/packed_vectors.dart) shows
how to bind two packed columns once and call `addScaled(seconds)` per step.
Putting the data in a numeric buffer only paid off when the update also ran
directly on that buffer.

## How close is Dentity to EnTT?

With 100,000 movers, the combined changes reduced movement time by **6.7×**
and movement with replacement by **2.8×** relative to PR #11. Packed movement
took **40% less time than an EnTT view** and **18% more than an owning group**.
With replacement it still took **4.2×** the view time and **5.7×** the group
time. Entity replacement is the largest remaining gap in this test.

These are CPU simulation times on an Apple M3 Pro, macOS 15.6 arm64. Flutter
rendering, input and display timing are outside the test. The results do
not predict a frame rate on a phone or in a browser.

### 100,000 movers

Times are milliseconds per step. Each cell shows the median of four run
medians, with the fastest and slowest run medians in parentheses. The last
column includes movement **and** replacing 1,000 movers every step.

| Implementation | Movement | Movement + 1% replacement |
| --- | ---: | ---: |
| PR #11 | 0.4927 (0.4841–0.5052) | 1.8298 (1.7680–1.8580) |
| Packed fields only | 0.9035 (0.8965–0.9091) | 2.3494 (2.2952–2.4365) |
| Packed bulk only | 0.0733 (0.0732–0.0733) | 1.2677 (1.2555–1.2746) |
| Replacement only | 0.5109 (0.4880–0.5565) | 1.2964 (1.2347–1.3980) |
| Updated object query | 0.3536 (0.3360–0.3920) | 1.0639 (1.0013–1.1570) |
| Updated queues + packed fields | 1.0998 (0.9635–1.5130) | 1.7243 (1.6825–1.8269) |
| Updated queues + packed bulk | 0.0736 (0.0734–0.0737) | 0.6495 (0.6439–0.6590) |
| EnTT view | 0.1225 (0.1221–0.1409) | 0.1535 (0.1534–0.1540) |
| EnTT owning group | 0.0624 (0.0623–0.0625) | 0.1145 (0.1142–0.1158) |

The comparison starts with [PR #11 at c5330ab](https://github.com/LeeMatthewHiggins/dentity/commit/c5330ab5616ab3ab1393c07eaf46f07e5f3bce34).
All builds use the same measurement and verification code for their language.

- **Packed fields only** registers packed position and velocity but keeps the
  normal ordered callback. Each field must find its slot in the buffer.
- **Packed bulk only** uses those columns with the original queues and the
  specialized vector operation. This comparison includes the benefit of
  doing the arithmetic in one loop without a callback per entity.
- **Replacement only** keeps the original object query. It changes the
  queues, slot links, storage validation and component writes. This can
  also change iteration costs because the links are shared by live buckets.
- **Updated object query** adds one type check per compatible column before
  the loop. It still visits each entity in order. The final two Dart rows
  use these changes with packed storage and either field or bulk access.
- **EnTT** uses its [C++ implementation](peers/entt/runtime.cpp) with a
  two-component view or a full owning group. The group keeps component
  pools aligned while entities change. Both run the same arithmetic through
  EnTT's iteration API. The Dart bulk path specializes in this one operation,
  so its timing says little about arbitrary systems.

For the combined bulk update, the median of the four per-run p95 values
was 0.083 ms for movement and 0.697 ms with replacement. The worst steps
were 0.163 ms and 4.210 ms respectively. None of the 960 measured steps
in either case exceeded 8.33 ms.

The replacement changes alone improved the replacement median by 29%.
They also raised its p95 from 2.350 to 2.444 ms, and movement alone went
from 0.493 to 0.511 ms. With the typed query change the movement median
fell to 0.354 ms. Enabling statistics on that object query was less consistent,
with medians ranging from 0.469 to 0.767 ms across the four runs.

### Where the time went

Each [packed column](../lib/src/component/packed_vector.dart) stores consecutive
pairs of doubles by entity ID. The bulk loop intersects two 32-bit occupancy
masks. It skips holes and uses two-lane SIMD for dense runs. The following
[exploratory trials](results/numeric/kernels.jsonl) used an earlier queue
implementation and two passes. They isolate the choice of loop for movement.

| Dense loop | Median ms |
| --- | ---: |
| Scalar arithmetic | 0.129 |
| One vector per iteration | 0.094 |
| Two vectors | 0.082 |
| Four vectors | 0.079 |
| Eight vectors | 0.074 |

The selected loop processes eight independent vectors per dense iteration.
The ordinary component objects still exist, preserving identity and extra
fields. Each column also reserves 16 bytes of numeric data per slot and
one occupancy bit, rounded up to whole words. A reference to an attached
vector retains its column. A very sparse scene can spend time scanning
empty words up to the smaller column's capacity. Custom entity filters
fall back to iterating the view.

## Allocations during replacement

At 100,000 movers and 1,000 replacements per step, the replacement changes
alone reduced estimated Dart heap bytes by **78%** and objects by **67%**.
The combined packed path used **75% fewer bytes** than the original object
query. Packed storage by itself slightly increased allocations.

| Dart implementation | Bytes per step | Objects per step |
| --- | ---: | ---: |
| PR #11 | 1,087,310 | 19,237 |
| Packed fields only | 1,120,081 | 19,249 |
| Packed bulk only | 1,120,957 | 19,278 |
| Replacement only | 243,854 | 6,267 |
| Updated object query | 243,169 | 6,258 |
| Updated queues + packed fields | 275,574 | 6,266 |
| Updated queues + packed bulk | 276,334 | 6,293 |

Pending spawns use the same per-ID links as live entities. A pending record
and a byte flag for duplicate deletion requests replace the previous map and
set entries. Draining a queue snapshots its length, so new requests from
listeners wait until the next drain. Reusing a compatible free ID avoids a
temporary record. The default manager also avoids creating closures for
column writes and skips previous-value reads when there are no listeners.
The world keeps a pending reference and a deletion flag per reserved slot.
New components and a snapshot of the caller's component list still allocate.

[Allocation rows](results/numeric/allocations.jsonl) come from separate Dart
VM JIT runs, with 20 warmup and 20 sampled steps in each direction. Values
are averages of the two estimates. Both use fresh isolates, validate the
same final checksum and reject garbage collections inside the sample.
The figures exclude initial population, external buffers and native memory.
Use them to compare allocation traffic. Resident memory and AOT allocation
require separate measurements.

## Check against a busier world

The [four-system workload](README.md#four-systems-and-mixed-archetypes)
uses ordinary components. It replaces 1%, changes tags on another 1% and
adds a burst every 20 steps. This checks whether the queue work helps when
membership keeps changing. Each row summarizes two runs of 100 measured
steps after 20 warmup steps with 100,000 movers.

| Registered types | PR #11 median ms | Updated median ms | Steps over budget, before → after |
| --- | ---: | ---: | ---: |
| 8 | 5.012 | 3.595 | 4 → 0 |
| 32 | 6.033 | 4.058 | 2 → 0 |
| 128 | 5.873 | 4.392 | 3 → 0 |

The final column counts individual simulation steps above 8.33 ms across
both passes. Even when the median fits comfortably, spikes can exceed that
budget. See [timings](results/numeric/mixed.jsonl) and
[allocation estimates](results/numeric/mixed-allocations.jsonl).

## Reproduce

Use a checkout containing the baseline commit, a Dart SDK, Bash and a C++20
compiler. These runs used Dart 3.12.2 native AOT and Apple Clang 17 with
`-O3 -DNDEBUG -ffp-contract=off`. The [EnTT build](peers/entt/build.sh)
downloads and checks the v4.0.0 header. For offline runs set
`DENTITY_ENTT_CACHE` to a directory containing `entt/entt.hpp`. Run from
the repository root on an otherwise idle machine.

```sh
dart pub get
out=$(bash benchmark/build_numeric.sh)
dart benchmark/numeric_compare.dart "$out" > "$out/timings-1.jsonl"
dart benchmark/numeric_compare.dart "$out" > "$out/timings-2.jsonl"
"$out/baseline-mixed" > "$out/base-a.jsonl"
"$out/optimized-mixed" > "$out/updated-a.jsonl"
"$out/optimized-mixed" --reverse > "$out/updated-b.jsonl"
"$out/baseline-mixed" --reverse > "$out/base-b.jsonl"
```

The [build script](build_numeric.sh) creates temporary trees for the baseline,
packed-only and replacement-only controls. Your checkout stays in place.
To measure allocation traffic in the same builds, follow
[the VM instructions](ALLOCATIONS.md) in `$out/baseline-src`,
`$out/packed-src`, `$out/queues-src` or the current checkout.

The [runner](numeric_compare.dart) executes every variant in forward and
reverse order, including reversing the workloads. Each case starts fresh
with 10,000 or 100,000 movers plus a stationary marker. Each step uses a
fixed simulation delta of 8,333 µs. Replacement destroys a rotating 1%
batch, flushes removals, creates fresh components and commits spawns before
movement. The timed region includes all those operations.

After 30 warmup and again after 240 measured steps, each implementation
checks slot ownership, population, visits, positions and the marker.
The runner checks each result against the original reference checksums
before writing either pass. The files include separate statistics-enabled
Dart cases, which are excluded from the cross-language comparison.

[First pair of runs](results/numeric/timings-1.jsonl) ·
[Second pair of runs](results/numeric/timings-2.jsonl)
