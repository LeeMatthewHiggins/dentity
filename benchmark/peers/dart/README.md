# Dart ECS comparisons

These standalone executables match the movement and 1% churn cases in
[Dentity's runtime benchmark](../../runtime.dart). They use ordinary Dart
object components, mutable double coordinates and immutable double velocities.
The additional position-only marker stays at the origin. Each executable runs
the peer's own systems and queries, with one fresh world per case.

| Peer | Movement | Structural changes |
| --- | --- | --- |
| [Dartemis 0.10.1](https://pub.dev/packages/dartemis/versions/0.10.1) | An all-of aspect supplies the active entities. Two cached typed mappers read components. | `process(-1)` commits deferred deletions without running the movement system. |
| [ECSly 0.1.0](https://pub.dev/packages/ecsly/versions/0.1.0) | An update schedule iterates prepared `iterRaw2` chunks over registered object columns. | Flush despawns, queue bundled spawns and let the query flush before iteration. |
| [TECS 1.0.12](https://pub.dev/packages/tecs/versions/1.0.12) | A registered system calls `queryEach` with reused parameters and typed row getters. | `instant.removeEntities` deletes a batch, then `instant.addComponents` populates each new ID. |

ECSly 1.x through 1.1.1 requires Dart 3.14. We pinned the compatible 0.1.0
release for Dart 3.12.2. Its extension components use a different storage
model, so these numbers cover its object API only. TECS components carry
their built-in entity ID. Its bulk removal shifts the remaining entries in
each column per removed row. Replacing 1,000 movers near the front of a
100,000-row archetype can take substantially longer than movement alone.

## Run

Use the same Dart SDK, machine and CPU load for every executable. From the
repository root, compile first and then run one process at a time.

```sh
cd benchmark/peers/dart
dart pub get --enforce-lockfile
dart analyze --fatal-infos
out=$(mktemp -d)
for peer in dartemis ecsly tecs; do
  dart compile exe "bin/$peer.dart" -o "$out/$peer"
done
for peer in dartemis ecsly tecs; do
  "$out/$peer" > "$out/$peer-a.jsonl"
done
for peer in tecs ecsly dartemis; do
  "$out/$peer" --reverse > "$out/$peer-b.jsonl"
done
echo "$out"
```

The [shared driver](lib/driver.dart) warms each case for 30 steps and times
240 steps at a fixed 8,333 µs simulation delta. Churn includes removal,
creation, membership updates and movement. The driver checks live counts,
marker state, visits, unique IDs, slot ownership and each position outside
the measured loop. All checks remain active in native AOT builds.

Expect four JSON lines per invocation. These totals include warmup and
match the [Dentity query run](../../results/query-a.jsonl).

| Movers | Mode | Replacements per step | Visits | Position checksum |
| ---: | --- | ---: | ---: | ---: |
| 10,000 | movement | 0 | 2,700,000 | 629549567010 |
| 10,000 | churn | 100 | 2,700,000 | 4527609728756 |
| 100,000 | movement | 0 | 27,000,000 | 6299397014040 |
| 100,000 | churn | 1,000 | 27,000,000 | 45278259992715 |
