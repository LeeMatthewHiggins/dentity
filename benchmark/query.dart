import 'package:dentity/dentity.dart';

import 'runtime.dart' as runtime;

export 'runtime.dart' show NumericWorkload;

runtime.NumericWorkload createWorkload(String method, int movers) {
  if (method != 'query2') throw ArgumentError.value(method, 'method');
  return runtime.prepareWorkload(movers, QueryMovement());
}

// Keep the harness buildable on older revisions without Query2.
class QueryMovement extends runtime.Movement {
  late final _query = world.query2<runtime.Position, runtime.Velocity>();

  @override
  void process(Duration delta) {
    _query.forEach((id, p, v) => integrate(p, v, delta));
  }
}

void main(List<String> args) => runtime.run(args, QueryMovement.new, 'query2');
