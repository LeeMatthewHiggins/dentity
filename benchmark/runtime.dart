import 'dart:convert';
import 'dart:io';

import 'package:dentity/dentity.dart';

const _warmup = 30;
const _samples = 240;
const _step = Duration(microseconds: 8333);

enum _Mode { movement, statistics, churn }

class Position extends Component {
  Position(this.slot, this.x, this.y);

  final int slot;
  double x;
  double y;

  @override
  Position clone() => Position(slot, x, y);

  @override
  int compareTo(covariant Position other) => slot.compareTo(other.slot);
}

class Velocity extends Component {
  Velocity(this.x, this.y);

  final double x;
  final double y;

  @override
  Velocity clone() => Velocity(x, y);

  @override
  int compareTo(covariant Velocity other) => x.compareTo(other.x);
}

class Movement extends EntitySystem {
  @override
  Set<Type> get filterTypes => {Position, Velocity};
  int visits = 0;

  @override
  void processEntity(
    Entity entity,
    ComponentManagerReadOnlyInterface manager,
    Duration delta,
  ) {
    final p = manager.getComponent<Position>(entity)!;
    final v = manager.getComponent<Velocity>(entity)!;
    integrate(p, v, delta);
  }

  void integrate(Position p, Velocity v, Duration delta) {
    final dt = delta.inMicroseconds / Duration.microsecondsPerSecond;
    p.x += v.x * dt;
    p.y += v.y * dt;
    visits++;
  }
}

void _run(int count, _Mode mode, bool reverse, Movement motion, String method) {
  final components = ComponentManager(
    archetypeManagerFactory: ArchetypeManagerBigInt.new,
    componentArrayFactories: {
      Position: () =>
          ContiguousSparseList<Position>(preallocateSize: count + 1),
      Velocity: () =>
          ContiguousSparseList<Velocity>(preallocateSize: count + 1),
    },
  );
  final world = World(components, EntityManager(components), [motion],
      enableStats: mode == _Mode.statistics);
  final batch = mode == _Mode.churn ? count ~/ 100 : 0;
  Entity spawn(int slot, int birth) => world.createEntity([
        Position(slot, birth.toDouble(), -birth.toDouble()),
        Velocity((slot % 53 + 1).toDouble(), (slot % 31 - 16).toDouble()),
      ]);

  // The fixed marker has no velocity. It should never enter the system.
  final marker = world.createEntity([Position(-1, 0, 0)]);
  final ids = List.generate(count, (i) => spawn(i, 0));
  world.flushEntityQueues();

  void advance(int tick) {
    if (batch > 0) {
      final start = tick % 100 * batch;
      for (int i = start; i < start + batch; i++) {
        world.destroyEntity(ids[i]);
      }
      world.flushEntityQueues();
      for (int i = start; i < start + batch; i++) {
        ids[i] = spawn(i, tick + 1);
      }
    }
    world.process(delta: _step);
  }

  bool matchesPosition(Position p, int ticks) {
    final slot = p.slot;
    final age = batch == 0 ? ticks : (ticks - 1 - slot ~/ batch) % 100 + 1;
    final birth = batch == 0 || age > ticks ? 0 : ticks - age + 1;
    final seconds = (birth == 0 ? ticks : age) * _step.inMicroseconds / 1e6;
    final x = birth + (slot % 53 + 1) * seconds;
    final y = -birth + (slot % 31 - 16) * seconds;
    return p.x.isFinite &&
        p.y.isFinite &&
        (p.x - x).abs() <= 1e-8 &&
        (p.y - y).abs() <= 1e-8;
  }

  // Do not rely on asserts in AOT builds. Verify each slot independently of
  // the concrete ID allocation/recycling policy and without timing checks.
  void checkCounters(int ticks) {
    if (motion.visits != count * ticks ||
        world.frameCount != ticks ||
        world.worldTime != _step * ticks ||
        world.entityManager.entities.length != count + 1 ||
        world.getComponent<Position>(marker)?.slot != -1) {
      throw StateError('Mismatched world counters or marker at tick $ticks');
    }
  }

  int verify(int ticks) {
    checkCounters(ticks);
    final seen = List.filled(count, false);
    int checksum = 0;
    for (final entity in motion.view) {
      final p = world.getComponent<Position>(entity)!;
      final slot = p.slot;
      if (seen[slot] || entity != ids[slot] || !matchesPosition(p, ticks)) {
        throw StateError(
            'Duplicate ID or wrong position at $slot, tick $ticks');
      }
      seen[slot] = true;
      checksum += ((p.x - p.y) * 1e6).round();
    }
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
  print(jsonEncode({
    'dart': Platform.version.split(' ').first,
    'os': Platform.operatingSystem,
    'reverse': reverse,
    'mode': mode.name,
    'method': method,
    'movers': count,
    'replacedPerStep': batch,
    'stepUs': _step.inMicroseconds,
    'warmup': _warmup,
    'samples': _samples,
    'visits': motion.visits,
    'checksum': checksum,
    'meanMs': ms(timings.reduce((a, b) => a + b) / _samples),
    'p50Ms': percentile(50),
    'p95Ms': percentile(95),
    'p99Ms': percentile(99),
    'maxMs': ms(timings.last),
    'over120Hz': timings.where((t) => t * 120 > clock.frequency).length,
  }));
}

void main(List<String> args) => run(args, Movement.new, 'getComponent');

void run(List<String> args, Movement Function() system, String method) {
  const full = [10000, 100000];
  final (counts, reverse) = switch (args) {
    [] => (full, false),
    ['--reverse'] => (full, true),
    // One replacement per churn step, with the same validation as a full run.
    ['--smoke'] => (const [100], false),
    _ => throw ArgumentError('Usage: runtime [--reverse | --smoke]'),
  };
  final cases = [
    for (final count in counts)
      for (final mode in _Mode.values) (count, mode)
  ];
  for (final (count, mode) in reverse ? cases.reversed : cases) {
    _run(count, mode, reverse, system(), method);
  }
}
