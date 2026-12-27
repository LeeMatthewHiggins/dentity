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

  double x;
  double y;

  @override
  Velocity clone() => Velocity(x, y);

  @override
  int compareTo(covariant Velocity other) => x.compareTo(other.x);
}

// Plug in lifecycle variants without importing newer batch APIs into the
// common harness, which also runs against historical Dentity checkouts.
abstract interface class Population {
  Entity idAt(int slot);
  void replace(int start, int end, int birth);
}

class Movement extends EntitySystem {
  Population? populate(int count) => null;

  @override
  Set<Type> get filterTypes => {Position, Velocity};
  int visits = 0;

  Map<Type, ComponentListFactory> columns(int capacity) => {
        Position: () =>
            ContiguousSparseList<Position>(preallocateSize: capacity),
        Velocity: () =>
            ContiguousSparseList<Velocity>(preallocateSize: capacity),
      };

  Component position(int slot, double x, double y) => Position(slot, x, y);
  Component velocity(double x, double y) => Velocity(x, y);

  (int, double, double) readPosition(Entity id) {
    final p = world.getComponent<Position>(id)!;
    return (p.slot, p.x, p.y);
  }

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

/// The allocation probe and timed run must exercise identical commands.
final class NumericWorkload {
  NumericWorkload(this.advance, this.verify, this._motion, this.batch);
  final void Function(int tick) advance;
  final int Function(int ticks) verify;
  final Movement _motion;
  final int batch;

  int get visits => _motion.visits;
}

NumericWorkload prepareWorkload(int count, Movement motion,
    {bool churn = true, bool statistics = false}) {
  final components = ComponentManager(
    archetypeManagerFactory: ArchetypeManagerBigInt.new,
    componentArrayFactories: motion.columns(count + 1),
  );
  final world = World(components, EntityManager(components), [motion],
      enableStats: statistics);
  final batch = churn ? count ~/ 100 : 0;
  Entity spawn(int slot, int birth) => world.createEntity([
        motion.position(slot, birth.toDouble(), -birth.toDouble()),
        motion.velocity(
            (slot % 53 + 1).toDouble(), (slot % 31 - 16).toDouble()),
      ]);

  // The fixed marker has no velocity. It should never enter the system.
  final marker = world.createEntity([motion.position(-1, 0, 0)]);
  final population = motion.populate(count);
  final ids =
      population == null ? List.generate(count, (i) => spawn(i, 0)) : null;
  Entity idAt(int slot) => population?.idAt(slot) ?? ids![slot];
  world.flushEntityQueues();

  void advance(int tick) {
    if (batch > 0) {
      final start = tick % 100 * batch;
      if (population != null) {
        population.replace(start, start + batch, tick + 1);
      } else {
        for (int i = start; i < start + batch; i++) {
          world.destroyEntity(ids![i]);
        }
        world.flushEntityQueues();
        for (int i = start; i < start + batch; i++) {
          ids![i] = spawn(i, tick + 1);
        }
      }
    }
    world.process(delta: _step);
  }

  bool matchesPosition(int slot, double actualX, double actualY, int ticks) {
    final age = batch == 0 ? ticks : (ticks - 1 - slot ~/ batch) % 100 + 1;
    final birth = batch == 0 || age > ticks ? 0 : ticks - age + 1;
    final seconds = (birth == 0 ? ticks : age) * _step.inMicroseconds / 1e6;
    final x = birth + (slot % 53 + 1) * seconds;
    final y = -birth + (slot % 31 - 16) * seconds;
    return actualX.isFinite &&
        actualY.isFinite &&
        (actualX - x).abs() <= 1e-8 &&
        (actualY - y).abs() <= 1e-8;
  }

  // Do not rely on asserts in AOT builds. Verify each slot independently of
  // the concrete ID allocation/recycling policy and without timing checks.
  void checkCounters(int ticks) {
    if (motion.visits != count * ticks ||
        world.frameCount != ticks ||
        world.worldTime != _step * ticks ||
        world.entityManager.entities.length != count + 1 ||
        motion.readPosition(marker) != (-1, 0.0, 0.0)) {
      throw StateError('Mismatched world counters or marker at tick $ticks');
    }
  }

  int verify(int ticks) {
    checkCounters(ticks);
    final seen = List.filled(count, false);
    int checksum = 0;
    for (final entity in motion.view) {
      final (slot, x, y) = motion.readPosition(entity);
      if (seen[slot] ||
          entity != idAt(slot) ||
          !matchesPosition(slot, x, y, ticks)) {
        throw StateError(
            'Duplicate ID or wrong position at $slot, tick $ticks');
      }
      seen[slot] = true;
      checksum += ((x - y) * 1e6).round();
    }
    if (seen.contains(false)) throw StateError('Missing entity at tick $ticks');
    return checksum;
  }

  return NumericWorkload(advance, verify, motion, batch);
}

void _run(int count, _Mode mode, bool reverse, Movement motion, String method) {
  final workload = prepareWorkload(count, motion,
      churn: mode == _Mode.churn, statistics: mode == _Mode.statistics);
  final advance = workload.advance;
  final verify = workload.verify;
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
    'replacedPerStep': workload.batch,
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
