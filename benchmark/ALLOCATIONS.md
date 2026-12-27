# Allocation and reference measurements

Use the same standalone Dart VM for each checkout. Run `dart pub get` at the
package root. For a comparison with an older checkout that has `World.query2`,
copy the current `benchmark/allocations.dart` and `benchmark/mixed.dart` into
its benchmark directory alongside `runtime.dart`. The reference benchmark
requires a version that also supports `World.ref`.

## Mixed allocation diagnostics

```sh
dart --new-gen-semi-initial-size=512 --new-gen-semi-max-size=512 \
  --old-gen-growth-space-ratio=95 --old-gen-growth-rate=8192 \
  --no-concurrent-mark --no-mark-when-idle benchmark/allocations.dart
```

Append `--reverse` to reverse the six cases. The harness uses one fresh isolate
group per workload. After 20 warmup steps and validation, the observer requests
a full collection and a reset of the VM allocation profile. It takes another
snapshot after **20 steps**, before final validation. This spans one burst
cycle. Compare the JSONL rows across matching mover counts, type counts,
visits, tag visits and checksums. A full timing run uses more simulation steps
and therefore has different checksums.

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
