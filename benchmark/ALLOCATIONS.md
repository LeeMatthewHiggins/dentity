# Allocation and reference measurements

Use the same standalone Dart VM for each checkout. Run `dart pub get` at the
package root. These probes run separately from native timings. The examples
below define a shell function to keep VM flags identical across measurements.

```sh
profile_dentity_allocations() {
  dart --new-gen-semi-initial-size=512 --new-gen-semi-max-size=512 \
    --old-gen-growth-space-ratio=95 --old-gen-growth-rate=8192 \
    --no-concurrent-mark --no-mark-when-idle "$@"
}
```

Use the [lifecycle comparison](LIFECYCLE.md) for the 120-step warmup,
100-step sampling window and separate class counts for reusable rows.

## Uniform 1% replacement

The [churn probe](churn_allocations.dart) uses the same workload as the
[numeric benchmark](numeric.dart). Each step destroys a rotating 1% batch,
flushes removals, respawns the same logical slots, then moves all entities
with the [runtime benchmark's](runtime.dart) 8,333 µs delta. A stationary
marker must remain outside the moving set.

```sh
profile_dentity_allocations benchmark/churn_allocations.dart query2
profile_dentity_allocations benchmark/churn_allocations.dart packed
profile_dentity_allocations benchmark/churn_allocations.dart packedFields
```

`query2` reads ordinary component objects. `packed` integrates the packed
columns directly. `packedFields` accesses those columns through component
fields with an ordinary typed query. This separates the effect of the storage
layout from that of the integration loop.

To profile the original `query2` code at `c5330ab`, run the following commands
from the current checkout after defining the shell function above. The
baseline imports the ordinary query adapter in place of the packed one, so
the old library stays unchanged.

```sh
base=$(mktemp -d)
git archive c5330ab lib pubspec.yaml benchmark/mixed.dart | tar -x -C "$base"
cp benchmark/runtime.dart benchmark/query.dart benchmark/allocations.dart \
  benchmark/churn_allocations.dart "$base/benchmark/"
cp benchmark/query.dart "$base/benchmark/numeric.dart"
(cd "$base" && dart pub get &&
  profile_dentity_allocations benchmark/churn_allocations.dart query2)
```

Append `--reverse` after the method to run 100,000 movers first. All paths
verify the world and independently check the summed position difference in
integer millionths after 20 warmup and 20 measured steps. The verification
and initial population fall outside the allocation window. The JSONL rows
must match these final counts across implementations and revisions.

| Movers | Replacements per step | Total visits | Checksum |
| ---: | ---: | ---: | ---: |
| 10,000 | 100 | 400,000 | 239125836513 |
| 100,000 | 1,000 | 4,000,000 | 2391260156725 |

Compare `bytesPerStep` and `objectsPerStep` only at the same population.
These measurements include movement, queue processing and replacement.
Preallocated numeric storage is outside the measurement, so a reduction in
allocation traffic does not establish a reduction in resident memory.

## Mixed allocation diagnostics

For a mixed comparison with an older checkout that has `World.query2`, copy
the current `benchmark/allocations.dart` and `benchmark/mixed.dart` into
its benchmark directory alongside `runtime.dart`.

```sh
profile_dentity_allocations benchmark/allocations.dart
```

Append `--reverse` to reverse the six cases. The 20 measured steps span
one burst cycle. Compare JSONL rows across matching mover counts, type
counts, visits, tag visits and checksums.

## How the VM probes work

Each probe uses a fresh isolate group per workload. After 20 warmup steps
and validation, the observer requests a full collection and resets the VM
allocation profile. It takes another snapshot **20 steps** later, before
final validation. A full timing run uses more simulation steps and therefore
has different checksums.

Dart 3.12.2 reports the same totals for current and accumulated instances
and bytes in [the VM class table](https://github.com/dart-lang/sdk/blob/3.12.2/runtime/vm/class_table.cc).
The harness subtracts the reset snapshot and checks the private VM service
`_getAllocationProfile` collection counters. Any collection during the window
invalidates the measurement and aborts the run. The VM flags above provide
extra nursery capacity and delay background collection. This interface and
the VM flags may change across SDKs.

`bytesPerStep` and `objectsPerStep` estimate Dart heap allocations in a JIT
run. They include small amounts of VM, timing and message overhead. The
observer processes service responses outside the measured isolate group.
These figures exclude external buffers and native allocations. Run the
unmodified native benchmark separately to measure speed.

## Component reads and retained references

```sh
out=$(mktemp -d)
dart compile exe benchmark/references.dart -o "$out/refs"
"$out/refs"
"$out/refs" --reverse
dart run benchmark/references.dart --memory
```

Native runs compare integer ID lookups with reads through previously captured
references. Both traverse the same 100,000 live positions in slot order and
check each pass's sum. Each method warms up for 30 passes and measures 240.
Reference creation and the stale-reference check after ID reuse happen
outside timed sections.

The separate VM run takes post-GC snapshots with zero, one and 100,000
captured references. No extra list of handles is retained. The first capture
grows the side table to the world size. The change in live list bytes
estimates that cost. The final snapshot reports live `EntityRef` class bytes
directly. Total heap change per slot includes small VM and measurement
overheads and can differ from the sum of those two estimates. Heap layout
varies by VM and target.
