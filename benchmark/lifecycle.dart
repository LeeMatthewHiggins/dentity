import 'package:dentity/dentity.dart';

import 'numeric.dart' show PackedMotion;
import 'query.dart' show QueryMovement;
import 'runtime.dart' as runtime;

/// Rows are allocated once during setup. Both paths rewrite all four
/// numeric fields inside the timed replacement, after removal commits.
class _Pool implements runtime.Population {
  _Pool(this.motion, int count, bool bulk) {
    List<Component> row(int i) => [
          motion.position(i, 0, 0),
          motion.velocity((i % 53 + 1).toDouble(), (i % 31 - 16).toDouble()),
        ];
    if (bulk) {
      batch = motion.world.entityBatch(Iterable.generate(count, row))..spawn();
    } else {
      rows = List.generate(count, row);
      ids = List.generate(count, (i) => motion.world.createEntity(rows[i]));
    }
  }

  final runtime.Movement motion;
  late final List<List<Component>> rows;
  EntityBatch? batch;
  late final List<Entity> ids;

  @override
  int idAt(int slot) => batch == null ? ids[slot] : batch![slot]!;

  @override
  void replace(int start, int end, int birth) {
    final world = motion.world;
    final group = batch;
    if (group == null) {
      for (var i = start; i < end; i++) {
        world.destroyEntity(ids[i]);
      }
    } else {
      group.destroy(start: start, end: end);
    }
    world.flushEntityQueues();
    for (var i = start; i < end; i++) {
      _reset(group?.componentsAt(i) ?? rows[i], i, birth);
    }
    if (group == null) {
      for (var i = start; i < end; i++) {
        ids[i] = world.createEntity(rows[i]);
      }
    } else {
      group.spawn(start: start, end: end);
    }
  }

  void _reset(List<Component> row, int slot, int birth) {
    final x = birth.toDouble();
    final dx = (slot % 53 + 1).toDouble();
    final dy = (slot % 31 - 16).toDouble();
    final point = row[0];
    if (point is Vector2Component) {
      point.x = x;
      point.y = -x;
      final speed = row[1] as Vector2Component;
      speed.x = dx;
      speed.y = dy;
    } else {
      (point as runtime.Position).x = x;
      point.y = -x;
      final speed = row[1] as runtime.Velocity;
      speed.x = dx;
      speed.y = dy;
    }
  }
}

class _ReusablePacked extends PackedMotion {
  _ReusablePacked(this.bulk);
  final bool bulk;

  @override
  runtime.Population populate(int count) => _Pool(this, count, bulk);
}

runtime.Population objectBatch(runtime.Movement movement, int count) =>
    _Pool(movement, count, true);

class _ReusableObjects extends QueryMovement {
  @override
  runtime.Population populate(int count) => objectBatch(this, count);
}

runtime.Movement Function() _factory(String method) => switch (method) {
      'packedBatch' => () => _ReusablePacked(true),
      'packedReuse' => () => _ReusablePacked(false),
      'query2Batch' => _ReusableObjects.new,
      'query2' => QueryMovement.new,
      'packed' => PackedMotion.new,
      _ => throw ArgumentError.value(method, 'method'),
    };

runtime.NumericWorkload createWorkload(String method, int count) =>
    runtime.prepareWorkload(count, _factory(method)());

void main(List<String> args) {
  const objects = bool.fromEnvironment('objects');
  final flags = args.where((arg) => arg == '--batch' || arg == '--reuse');
  final method = switch ((objects, flags.toList())) {
    (true, []) => 'query2',
    (true, ['--batch']) => 'query2Batch',
    (false, []) => 'packed',
    (false, ['--batch']) => 'packedBatch',
    (false, ['--reuse']) => 'packedReuse',
    _ => throw ArgumentError('Select one supported lifecycle method'),
  };
  runtime.run(args.where((arg) => !flags.contains(arg)).toList(),
      _factory(method), method);
}
