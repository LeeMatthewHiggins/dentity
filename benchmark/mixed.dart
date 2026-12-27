import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dentity/dentity.dart';

import 'runtime.dart' show Movement, Position, Velocity;

const _warmup = 20;
const _samples = 100;
const _burstEvery = 20;
const _step = Duration(microseconds: 8333);

// Reified generic pairs give us 144 distinct component types without codegen.
// Each marker has no mutable state and can be shared by every matching slot.
class _Tag<T> extends Component {
  @override
  _Tag<T> clone() => _Tag<T>();

  @override
  int compareTo(covariant _Tag<T> other) => 0;
}

void _eachType(void Function<T>() visit) {
  visit<int>();
  visit<double>();
  visit<num>();
  visit<String>();
  visit<bool>();
  visit<Duration>();
  visit<DateTime>();
  visit<Uri>();
  visit<Symbol>();
  visit<RegExp>();
  visit<Pattern>();
  visit<BigInt>();
}

class _Motion extends Movement {
  late final _query = world.query2<Position, Velocity>();

  @override
  void process(Duration delta) {
    _query.forEach((id, p, v) => integrate(p, v, delta));
  }
}

class _Tagged extends EntitySystem {
  _Tagged(Type tag) : filterTypes = {Position, tag};
  @override
  final Set<Type> filterTypes;
  int visits = 0;
  int slotSum = 0;

  @override
  void processEntity(Entity entity, ComponentManagerReadOnlyInterface manager,
      Duration delta) {
    visits++;
    slotSum += manager.getComponent<Position>(entity)!.slot;
  }
}

/// Optional VM service sampling points, both outside the timed loop.
typedef MixedHook = FutureOr<void> Function(int movers, int types);

Future<void> main(List<String> args) => runMixed(args);

Iterable<(int, int)> mixedCases(List<String> args) {
  if (args.isNotEmpty && (args.length != 1 || args.single != '--reverse')) {
    throw ArgumentError('Usage: mixed [--reverse]');
  }
  final cases = [
    for (final count in [10000, 100000])
      for (final types in [8, 32, 128]) (count, types),
  ];
  return args.isEmpty ? cases : cases.reversed;
}

Future<void> runMixed(List<String> args,
    {int samples = _samples,
    (int, int)? onlyCase,
    MixedHook? afterWarmup,
    MixedHook? beforeVerify}) async {
  if (samples < 1) {
    throw RangeError.value(samples, 'samples', 'Must be positive');
  }
  final cases = mixedCases(args);
  if (onlyCase != null && !cases.contains(onlyCase)) {
    throw ArgumentError.value(onlyCase, 'onlyCase', 'Unknown mixed workload');
  }
  for (final (count, types) in cases) {
    if (onlyCase != null && onlyCase != (count, types)) continue;
    await _run(
        count, types, args.isNotEmpty, samples, afterWarmup, beforeVerify);
  }
}

Future<void> _run(int count, int types, bool reverse, int samples,
    MixedHook? afterWarmup, MixedHook? beforeVerify) async {
  final tags = <Component>[];
  final sparse = <SparseList<Component>>[];
  final factories = <Type, ComponentListFactory>{
    Position: () => ContiguousSparseList<Position>(preallocateSize: count),
    Velocity: () => ContiguousSparseList<Velocity>(preallocateSize: count),
  };
  _eachType(<A>() {
    _eachType(<B>() {
      if (factories.length == types) return;
      final tag = _Tag<(A, B)>();
      final column = SimpleSparseList<_Tag<(A, B)>>();
      tags.add(tag);
      sparse.add(column);
      factories[tag.runtimeType] = () => column;
    });
  });
  if (tags.length != types - 2) throw StateError('Unexpected tag count');
  final storage = ComponentManager(
    archetypeManagerFactory: ArchetypeManagerBigInt.new,
    componentArrayFactories: factories,
  );
  final motion = _Motion();
  final filters = [for (final tag in tags.take(3)) _Tagged(tag.runtimeType)];
  final world = World(storage, EntityManager(storage), [motion, ...filters]);
  final batch = count ~/ 100;
  // Two permanent flags, a moving flag and one of 3, 27 or 123 lanes.
  final lanes = tags.length - 3;
  int lane(int slot) => 3 + slot % lanes;
  int extraLane(int slot, int tick) =>
      3 +
      (slot + 1 + (slot ~/ lanes + tick ~/ _burstEvery) % (lanes - 1)) % lanes;
  bool burst(int tick) => (tick + 1) % _burstEvery == 0;
  Entity spawn(int slot, int birth) {
    final origin = birth.toDouble();
    final vx = (slot % 53 + 1).toDouble();
    final vy = (slot % 31 - 16).toDouble();
    return world.createEntity([
      Position(slot, origin, -origin),
      Velocity(vx, vy),
      if (slot % 4 == 0) tags[0],
      if (slot % 17 == 0) tags[1],
      tags[lane(slot)],
    ]);
  }

  final ids = List.generate(count, (slot) => spawn(slot, 0));
  world.flushEntityQueues();

  // The marked 1% is half a cycle away from the replacement batch. Give
  // these entities a second lane for one tick every 20 steps, then drop it.
  void mark(int tick, bool add) {
    final start = (tick + 50) % 100 * batch;
    final fragment = burst(tick);
    for (int i = start; i < start + batch; i++) {
      if (add) {
        world.addComponents(ids[i], [
          tags[2],
          if (fragment) tags[extraLane(i, tick)],
        ]);
      } else {
        world.removeComponents(ids[i], [
          tags[2].runtimeType,
          if (fragment) tags[extraLane(i, tick)].runtimeType,
        ]);
      }
    }
  }

  void advance(int tick) {
    if (tick > 0) mark(tick - 1, false);
    final start = tick % 100 * batch;
    final end = start + batch;
    for (int i = start; i < end; i++) {
      world.destroyEntity(ids[i]);
    }
    world.flushEntityQueues();
    for (int i = start; i < end; i++) {
      ids[i] = spawn(i, tick + 1);
    }
    mark(tick, true);
    world.process(delta: _step);
  }

  void verifyVisits(int ticks) {
    if (motion.visits != count * ticks) {
      throw StateError('Incorrect movement visits at tick $ticks');
    }
    for (final (filter, stride) in [(filters[0], 4), (filters[1], 17)]) {
      final n = (count + stride - 1) ~/ stride;
      if (filter.visits != n * ticks ||
          filter.slotSum != stride * n * (n - 1) ~/ 2 * ticks) {
        throw StateError('Incorrect stride-$stride visits at tick $ticks');
      }
    }
    var markedSum = 0;
    for (int t = 0; t < ticks; t++) {
      final start = (t + 50) % 100 * batch;
      markedSum += batch * (2 * start + batch - 1) ~/ 2;
    }
    if (filters[2].visits != batch * ticks || filters[2].slotSum != markedSum) {
      throw StateError('Incorrect temporary tag visits at tick $ticks');
    }
  }

  void verifyPosition(Position p, int ticks) {
    final tick = ticks - 1;
    final group = p.slot ~/ batch;
    final birth = group > tick ? 0 : tick - (tick - group) % 100 + 1;
    final age = birth == 0 ? ticks : ticks - birth + 1;
    final seconds = age * _step.inMicroseconds / 1e6;
    final dx = p.x - (birth + (p.slot % 53 + 1) * seconds);
    final dy = p.y - (-birth + (p.slot % 31 - 16) * seconds);
    if (!dx.isFinite || !dy.isFinite || dx.abs() > 1e-8 || dy.abs() > 1e-8) {
      throw StateError('Invalid position at slot ${p.slot}, tick $ticks');
    }
  }

  int verifyTags(int slot, int tick, List<int> expectedCounts) {
    final id = ids[slot];
    final marked = slot ~/ batch == (tick + 50) % 100;
    final expected = [
      if (slot % 4 == 0) 0,
      if (slot % 17 == 0) 1,
      if (marked) 2,
      lane(slot),
      if (marked && burst(tick)) extraLane(slot, tick),
    ];
    final mask = storage.archetypeManager.getArchetype([
      Position,
      Velocity,
      for (final i in expected) tags[i].runtimeType,
    ]);
    if (world.entityManager.getArchetype(id) != mask) {
      throw StateError('Wrong archetype at slot $slot');
    }
    int checksum = 0;
    for (final i in expected) {
      if (!identical(sparse[i][id], tags[i])) {
        throw StateError('Missing tag $i at slot $slot');
      }
      expectedCounts[i]++;
      checksum += (slot + 1) * (i + 1);
    }
    return checksum;
  }

  Set<Entity> verifyPopulation(int ticks) {
    final manager = world.entityManager;
    final live = manager.entities.toSet();
    if (manager.entityCount != count ||
        live.length != count ||
        world.frameCount != ticks ||
        world.worldTime != _step * ticks) {
      throw StateError('Wrong live count or clock at tick $ticks');
    }
    return live;
  }

  int verify(int ticks) {
    verifyVisits(ticks);
    final live = verifyPopulation(ticks);
    final expectedCounts = List.filled(tags.length, 0);
    int checksum = 0;
    for (final id in motion.view) {
      final p = world.getComponent<Position>(id)!;
      if (!live.remove(id) || ids[p.slot] != id) {
        throw StateError('Duplicate or invalid mover ${p.slot} at tick $ticks');
      }
      verifyPosition(p, ticks);
      checksum += verifyTags(p.slot, ticks - 1, expectedCounts);
      checksum += ((p.x - p.y) * 1e6).round();
    }
    if (live.isNotEmpty) throw StateError('Missing mover at tick $ticks');
    for (var i = 0; i < tags.length; i++) {
      if (sparse[i].length != expectedCounts[i]) {
        throw StateError('Stale component in sparse column $i');
      }
    }
    return checksum;
  }

  for (int i = 0; i < _warmup; i++) {
    advance(i);
  }
  verify(_warmup);
  final timings = List<int>.filled(samples, 0);
  final clock = Stopwatch();
  if (afterWarmup != null) await afterWarmup(count, types);
  clock.start();
  for (int i = 0; i < samples; i++) {
    final start = clock.elapsedTicks;
    advance(i + _warmup);
    timings[i] = clock.elapsedTicks - start;
  }
  clock.stop();
  if (beforeVerify != null) await beforeVerify(count, types);
  final checksum = verify(_warmup + samples);
  print(jsonEncode({
    'mode': 'mixed',
    'method': 'query2',
    'dart': Platform.version.split(' ').first,
    'os': Platform.operatingSystem,
    'reverse': reverse,
    'movers': count,
    'types': types,
    'systems': 1 + filters.length,
    'replacedPerStep': batch,
    'taggedPerStep': batch,
    'burstEvery': _burstEvery,
    'stepUs': _step.inMicroseconds,
    'warmup': _warmup,
    'samples': samples,
    'visits': motion.visits,
    'tagVisits': [for (final filter in filters) filter.visits],
    'checksum': checksum,
    ..._timingSummary(timings, clock.frequency),
  }));
}

Map<String, num> _timingSummary(List<int> timings, int frequency) {
  timings.sort();
  double milliseconds(num ticks) => ticks * 1000 / frequency;
  final total = timings.reduce((a, b) => a + b);
  return {
    'meanMs': milliseconds(total / timings.length),
    for (final p in [50, 95, 99])
      'p${p}Ms': milliseconds(timings[(timings.length * p / 100).ceil() - 1]),
    'maxMs': milliseconds(timings.last),
    'over120Hz': timings.where((t) => t * 120 > frequency).length,
  };
}
