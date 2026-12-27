// Damage simulation with the pre-typed API, typed queries and cached groups.
// Keep the inputs and verification aligned with peers/entt/queries.cpp.
import 'dart:convert';
import 'dart:io';

import 'package:dentity/dentity.dart';

const _warmup = 30;
const _samples = 240;

enum _Mode { dense, sparse, excluded, edits }

enum _Method { manual, query, group }

abstract class _Stat extends Component {
  _Stat(this.value);
  int value;
  @override
  int compareTo(covariant _Stat other) => value.compareTo(other.value);
}

final class Hull extends _Stat {
  Hull(super.value);
  @override
  Hull clone() => Hull(value);
}

final class Hit extends _Stat {
  Hit(super.value);
  @override
  Hit clone() => Hit(value);
}

final class Armour extends _Stat {
  Armour(super.value);
  @override
  Armour clone() => Armour(value);
}

final class Boost extends _Stat {
  Boost(super.value);
  @override
  Boost clone() => Boost(value);
}

final class Shield extends _Stat {
  Shield(super.value);
  @override
  Shield clone() => Shield(value);
}

final class Disabled extends Component {
  @override
  Disabled clone() => Disabled();
  @override
  int compareTo(covariant Disabled other) => 0;
}

class _Damage {
  int visits = 0;

  void _three(Entity id, Hull hull, Hit hit, Armour armour) {
    hull.value -= hit.value - armour.value;
    visits++;
  }

  void _four(Entity id, Hull hull, Hit hit, Armour armour, Boost boost) {
    hull.value -= hit.value - armour.value + boost.value;
    visits++;
  }

  void _five(
    Entity id,
    Hull hull,
    Hit hit,
    Armour armour,
    Boost boost,
    Shield shield,
  ) {
    hull.value -= hit.value - armour.value + boost.value - shield.value;
    visits++;
  }

  // Use the original API with prebound columns. Do no type-map lookups in
  // the loop and only inspect Disabled for the two cases with exclusions.
  void Function() _manual(World world, int width, bool filter) {
    final targets = world.committedView({
      Hull,
      Hit,
      Armour,
      if (width >= 4) Boost,
      if (width == 5) Shield,
    });
    final hull = world.column<Hull>();
    final hit = world.column<Hit>();
    final armour = world.column<Armour>();
    final boost = world.column<Boost>();
    final shield = world.column<Shield>();
    final disabled = world.column<Disabled>();
    @pragma('vm:prefer-inline')
    void scan(void Function(Entity) apply) {
      for (final id in targets) {
        if (!filter || disabled[id] == null) apply(id);
      }
    }

    if (width == 3) {
      return () => scan((id) => _three(id, hull[id]!, hit[id]!, armour[id]!));
    }
    if (width == 4) {
      return () =>
          scan((id) => _four(id, hull[id]!, hit[id]!, armour[id]!, boost[id]!));
    }
    return () => scan((id) =>
        _five(id, hull[id]!, hit[id]!, armour[id]!, boost[id]!, shield[id]!));
  }

  void Function() bind(World world, _Method method, int width, bool filter) {
    if (method == _Method.manual) return _manual(world, width, filter);
    final exclude = filter ? const {Disabled} : const <Type>{};
    final grouped = method == _Method.group;
    if (width == 3) {
      final q = grouped
          ? world.group3<Hull, Hit, Armour>(exclude: exclude, autoFlush: false)
          : world.query3<Hull, Hit, Armour>(exclude: exclude, autoFlush: false);
      return () => q.forEach(_three);
    }
    if (width == 4) {
      final q = grouped
          ? world.group4<Hull, Hit, Armour, Boost>(
              exclude: exclude, autoFlush: false)
          : world.query4<Hull, Hit, Armour, Boost>(
              exclude: exclude, autoFlush: false);
      return () => q.forEach(_four);
    }
    final q = grouped
        ? world.group5<Hull, Hit, Armour, Boost, Shield>(
            exclude: exclude, autoFlush: false)
        : world.query5<Hull, Hit, Armour, Boost, Shield>(
            exclude: exclude, autoFlush: false);
    return () => q.forEach(_five);
  }
}

void _run(_Method method, _Mode mode, int width, int count, bool reverse) {
  final world = (WorldBuilder()
        ..register<Hull>()
        ..register<Hit>()
        ..register<Armour>()
        ..register<Boost>()
        ..register<Shield>()
        ..register<Disabled>())
      .build();
  final filter = mode == _Mode.excluded || mode == _Mode.edits;
  final batch = count ~/ 100;
  final ids = List.generate(
    count,
    (i) => world.createEntity([
      Hull(50000 + i),
      Hit(20 + i % 17),
      if (mode != _Mode.sparse || i % 10 == 0) Armour(i % 11),
      if (width >= 4) Boost(i % 7),
      if (width == 5) Shield(i % 3),
      if (filter && i.isOdd) Disabled(),
    ]),
  );
  world.flushEntityQueues();
  final disabled = world.column<Disabled>();
  final damage = _Damage();
  final apply = damage.bind(world, method, width, filter);

  void step(int tick) {
    if (mode == _Mode.edits) {
      final first = tick % 100 * batch;
      for (var i = first; i < first + batch; i++) {
        final id = ids[i];
        if (disabled[id] != null) {
          world.removeComponents(id, const [Disabled]);
        } else {
          world.addComponents(id, [Disabled()]);
        }
      }
    }
    apply();
  }

  (int, bool) eligibility(int i, int ticks) {
    var off = filter && i.isOdd;
    var active = off || (mode == _Mode.sparse && i % 10 != 0) ? 0 : ticks;
    // Each toggle adds or subtracts all remaining ticks from this slot.
    if (mode == _Mode.edits) {
      for (var t = i ~/ batch; t < ticks; t += 100) {
        off = !off;
        active += off ? t - ticks : ticks - t;
      }
    }
    return (active, off);
  }

  int verify(int ticks) {
    var expected = 0;
    var checksum = 0;
    for (var i = 0; i < count; i++) {
      final (active, off) = eligibility(i, ticks);
      final perHit = 20 +
          i % 17 -
          i % 11 +
          (width >= 4 ? i % 7 : 0) -
          (width == 5 ? i % 3 : 0);
      final hull = world.getComponent<Hull>(ids[i])!.value;
      if (hull != 50000 + i - perHit * active ||
          off != (disabled[ids[i]] != null)) {
        throw StateError(
          'Wrong hull or membership at slot $i after $ticks steps',
        );
      }
      expected += active;
      checksum += hull * (i + 1);
    }
    if (damage.visits != expected) throw StateError('Wrong visit count');
    return checksum;
  }

  for (var i = 0; i < _warmup; i++) {
    step(i);
  }
  verify(_warmup);
  final clock = Stopwatch()..start();
  final timings = List<int>.generate(_samples, (sample) {
    final start = clock.elapsedTicks;
    step(sample + _warmup);
    return clock.elapsedTicks - start;
  }, growable: false);
  clock.stop();
  final checksum = verify(_warmup + _samples);
  timings.sort();
  double ms(int p) =>
      timings[(_samples * p / 100).ceil() - 1] * 1000 / clock.frequency;
  print(
    jsonEncode({
      'dart': Platform.version.split(' ').first,
      'os': Platform.operatingSystem,
      'method': method.name,
      'mode': mode.name,
      'components': width,
      'entities': count,
      'reverse': reverse,
      'warmup': _warmup,
      'samples': _samples,
      'visits': damage.visits,
      'checksum': checksum,
      'p50Ms': ms(50),
      'p95Ms': ms(95),
      'p99Ms': ms(99),
      'maxMs': ms(100),
    }),
  );
}

void main(List<String> args) {
  final (count, reverse) = switch (args) {
    [_] => (100000, false),
    [_, '--reverse'] => (100000, true),
    [_, '--smoke'] => (100, false),
    _ => throw ArgumentError(
        'Usage: queries manual|query|group [--smoke|--reverse]',
      ),
  };
  final method = _Method.values.byName(args.first);
  final cases = [
    for (var width = 3; width <= 5; width++)
      for (final mode in _Mode.values) (width, mode),
  ];
  for (final (width, mode) in reverse ? cases.reversed : cases) {
    _run(method, mode, width, count, reverse);
  }
}
