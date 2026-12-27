import 'package:dentity/dentity.dart';

import 'lifecycle.dart' show objectBatch;
import 'runtime.dart' as runtime;

/// Use the same movement kernel, counters and replacement pool as query2.
final class _Grouped extends runtime.Movement {
  _Grouped(this.batch);
  final bool batch;
  late final _group = world.group2<runtime.Position, runtime.Velocity>();

  @override
  runtime.Population? populate(int count) =>
      batch ? objectBatch(this, count) : null;

  @override
  void process(Duration delta) {
    _group.forEach((id, p, v) => integrate(p, v, delta));
  }
}

void main(List<String> args) {
  final batch = args.contains('--batch');
  runtime.run(args.where((a) => a != '--batch').toList(), () => _Grouped(batch),
      batch ? 'group2Batch' : 'group2');
}
