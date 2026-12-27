// Match benchmark/runtime.dart while keeping peer dependencies isolated.
import 'dart:convert';
import 'dart:io';

const _warmup = 30;
const _samples = 240;
const _stepUs = 8333;
const stepSeconds = _stepUs / Duration.microsecondsPerSecond;

enum _Mode { movement, churn }

typedef Inspect<E> = void Function(E entity, int slot, double x, double y);

/// Leave component types, membership, iteration and movement to each ECS.
/// The only external state is a slot-to-ID map for churn and verification.
abstract class Peer<E> {
  int get visits;
  int get entityCount;
  E createMarker();
  E spawn(int slot, int birth);
  void flush() {}
  void remove(List<E> ids, int start, int end);
  void step();
  bool markerIntact(E marker);
  void inspect(Inspect<E> check);
}

void run<E>(List<String> args, String method, Peer<E> Function() create) {
  if (args.isNotEmpty && (args.length != 1 || args.single != '--reverse')) {
    throw ArgumentError('Usage: $method [--reverse]');
  }
  final cases = [
    for (final count in [10000, 100000])
      for (final mode in _Mode.values) (count, mode),
  ];
  for (final (count, mode) in args.isEmpty ? cases : cases.reversed) {
    _run(count, mode, args.isNotEmpty, method, create());
  }
}

void _run<E>(int count, _Mode mode, bool reverse, String method, Peer<E> peer) {
  final batch = mode == _Mode.churn ? count ~/ 100 : 0;
  final marker = peer.createMarker();
  final ids = List.generate(count, (i) => peer.spawn(i, 0));
  peer.flush();

  void advance(int tick) {
    if (batch > 0) {
      final start = tick % 100 * batch;
      peer.remove(ids, start, start + batch);
      for (var i = start; i < start + batch; i++) {
        ids[i] = peer.spawn(i, tick + 1);
      }
    }
    peer.step();
  }

  int verify(int ticks) {
    if (peer.visits != count * ticks ||
        peer.entityCount != count + 1 ||
        !peer.markerIntact(marker)) {
      throw StateError('Mismatched world counters or marker at tick $ticks');
    }

    final seen = List.filled(count, false);
    final entities = <E>{marker};
    var checksum = 0;
    peer.inspect((entity, slot, x, y) {
      if (slot < 0 ||
          slot >= count ||
          seen[slot] ||
          entity != ids[slot] ||
          !entities.add(entity)) {
        throw StateError('Duplicate or incorrect ID at $slot, tick $ticks');
      }
      _checkPosition(slot, x, y, batch, ticks);
      seen[slot] = true;
      checksum += ((x - y) * 1e6).round();
    });
    if (seen.contains(false)) throw StateError('Missing entity at tick $ticks');
    return checksum;
  }

  for (var i = 0; i < _warmup; i++) {
    advance(i);
  }
  verify(_warmup);
  final timings = List<int>.filled(_samples, 0);
  final clock = Stopwatch()..start();
  for (var i = 0; i < _samples; i++) {
    final start = clock.elapsedTicks;
    advance(i + _warmup);
    timings[i] = clock.elapsedTicks - start;
  }
  clock.stop();
  final checksum = verify(_warmup + _samples);
  timings.sort();
  double ms(num ticks) => ticks * 1000 / clock.frequency;
  double percentile(int p) => ms(timings[(_samples * p / 100).ceil() - 1]);
  print(
    jsonEncode({
      'dart': Platform.version.split(' ').first,
      'os': Platform.operatingSystem,
      'reverse': reverse,
      'mode': mode.name,
      'method': method,
      'movers': count,
      'replacedPerStep': batch,
      'stepUs': _stepUs,
      'warmup': _warmup,
      'samples': _samples,
      'visits': peer.visits,
      'checksum': checksum,
      'meanMs': ms(timings.reduce((a, b) => a + b) / _samples),
      'p50Ms': percentile(50),
      'p95Ms': percentile(95),
      'p99Ms': percentile(99),
      'maxMs': ms(timings.last),
      'over120Hz': timings.where((t) => t * 120 > clock.frequency).length,
    }),
  );
}

void _checkPosition(int slot, double x, double y, int batch, int ticks) {
  final age = batch == 0 ? ticks : (ticks - 1 - slot ~/ batch) % 100 + 1;
  final birth = batch == 0 || age > ticks ? 0 : ticks - age + 1;
  final seconds = (birth == 0 ? ticks : age) * _stepUs / 1e6;
  final expectedX = birth + (slot % 53 + 1) * seconds;
  final expectedY = -birth + (slot % 31 - 16) * seconds;
  if (!x.isFinite ||
      !y.isFinite ||
      (x - expectedX).abs() > 1e-8 ||
      (y - expectedY).abs() > 1e-8) {
    throw StateError('Wrong position at $slot, tick $ticks');
  }
}
