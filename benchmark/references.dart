// Native reads: dart compile exe benchmark/references.dart -o /tmp/refs
// Retained heap (separate VM run): dart run benchmark/references.dart --memory
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:dentity/dentity.dart';

import 'allocations.dart' show profileWorkers, snapshot;
import 'runtime.dart' show Position;

const _count = 100000;
const _warmup = 30;
const _samples = 240;

Future<void> main(List<String> args, [SendPort? observer]) async {
  final mode = switch (args) {
    [] => 'forward',
    ['--reverse'] => 'reverse',
    ['--memory'] => 'memory',
    _ => throw ArgumentError('Usage: references [--reverse | --memory]'),
  };
  if (mode == 'memory' && observer == null) return profileWorkers([args]);
  final world = World.create(components: [Position], initialCapacity: _count);
  final ids = List.generate(
      _count, (i) => world.createEntity([Position(i, i.toDouble(), 0)]),
      growable: false);
  world.flushEntityQueues();
  if (observer != null) return _measureHeap(world, ids, observer);
  _measureReads(world, ids, mode == 'reverse');
}

int _byId(World world, List<Entity> ids) {
  var sum = 0;
  for (final id in ids) {
    sum += world.getComponent<Position>(id)!.slot;
  }
  return sum;
}

int _byRef(World world, List<EntityRef> refs) {
  var sum = 0;
  for (final ref in refs) {
    sum += ref.read<Position>(world)!.slot;
  }
  return sum;
}

void _measureReads(World world, List<Entity> ids, bool reverse) {
  final refs = ids.map(world.ref).toList(growable: false);
  for (var i = 0; i < ids.length; i++) {
    if (world.resolve(refs[i]) != ids[i] ||
        refs[i].read<Position>(world)?.slot != i) {
      throw StateError('Invalid reference at slot $i');
    }
  }
  final variants = [
    ('integer', () => _byId(world, ids)),
    ('checked', () => _byRef(world, refs)),
  ];
  for (final (method, read) in reverse ? variants.reversed : variants) {
    _timeReads(method, read, reverse);
  }
  _verifyRecycling(world, ids.first, refs.first);
}

void _verifyRecycling(World world, Entity id, EntityRef old) {
  world.destroyEntity(id);
  world.flushEntityQueues();
  final replacement = world.createEntity([Position(-1, 0, 0)]);
  world.flushEntityQueues();
  if (replacement != id ||
      old.read<Position>(world) != null ||
      world.ref(replacement).read<Position>(world)?.slot != -1) {
    throw StateError('Reference survived entity recycling');
  }
}

void _timeReads(String method, int Function() read, bool reverse) {
  const expected = _count * (_count - 1) ~/ 2;
  final timings = List<int>.filled(_samples, 0);
  final clock = Stopwatch()..start();
  var checksum = 0;
  for (int i = -_warmup; i < _samples; i++) {
    final start = clock.elapsedTicks;
    final total = read();
    final duration = clock.elapsedTicks - start;
    if (total != expected) throw StateError('Wrong $method sum at step $i');
    if (i >= 0) timings[i] = duration;
    checksum += total;
  }
  clock.stop();
  final ms = [for (final t in timings) t * 1000 / clock.frequency]..sort();
  double percentile(int p) => ms[(ms.length * p / 100).ceil() - 1];
  print(jsonEncode({
    'mode': 'references',
    'method': method,
    'dart': Platform.version.split(' ').first,
    'os': Platform.operatingSystem,
    'reverse': reverse,
    'movers': _count,
    'warmup': _warmup,
    'samples': _samples,
    'visits': _count * (_samples + _warmup),
    'checksum': checksum,
    'meanMs': ms.reduce((x, y) => x + y) / ms.length,
    for (final p in [50, 95, 99]) 'p${p}Ms': percentile(p),
    'maxMs': ms.last,
    'p50NsPerRead': percentile(50) * 1e6 / _count,
  }));
}

void _capture(World world, List<Entity> ids) {
  for (final id in ids) {
    world.ref(id);
  }
}

Future<void> _measureHeap(
    World world, List<Entity> ids, SendPort observer) async {
  // Prime the lookup code on an unrelated world before sampling the subject.
  final warm = World.create(components: [Position]);
  final other = warm.createEntity([Position(-1, 0, 0)]);
  warm.flushEntityQueues();
  _capture(warm, [other]);
  warm.destroyEntity(other);
  warm.flushEntityQueues();
  await _live(observer);
  final baseline = await _live(observer);
  final first = world.ref(ids.first);
  final one = await _live(observer);
  // Intentionally keep no list of handles. The only owner is the side table.
  _capture(world, ids);
  final all = await _live(observer);
  if (baseline.tokens != 0 ||
      one.tokens != 1 ||
      all.tokens != _count ||
      !identical(first, world.ref(ids.first))) {
    throw StateError('Unexpected retained reference count');
  }
  _verifyRecycling(world, ids.first, first);
  final bytes = all.heap - baseline.heap;
  print(jsonEncode({
    'mode': 'referenceMemory',
    'dart': Platform.version.split(' ').first,
    'os': Platform.operatingSystem,
    'movers': _count,
    'baselineHeapBytes': baseline.heap,
    'firstHeapBytes': one.heap,
    'allHeapBytes': all.heap,
    'incrementalBytes': bytes,
    'bytesPerSlot': bytes / _count,
    'sideTableListBytes': one.lists - baseline.lists,
    'sideTableBytesPerSlot': (one.lists - baseline.lists) / _count,
    'tokenBytes': all.tokenBytes,
    'bytesPerToken': all.tokenBytes / all.tokens,
  }));
}

Future<({int heap, int lists, int tokens, int tokenBytes})> _live(
    SendPort observer) async {
  final row = await snapshot(observer, 'live');
  return (
    heap: row['heapUsage']!,
    lists: row['listBytes']!,
    tokens: row['tokens']!,
    tokenBytes: row['tokenBytes']!,
  );
}
