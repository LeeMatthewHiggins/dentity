import 'package:dentity/dentity.dart';

import 'runtime.dart' as runtime;

// Keep the harness buildable on older revisions without Query2.
class _QueryMovement extends runtime.Movement {
  late final _query = world.query2<runtime.Position, runtime.Velocity>();

  @override
  void process(Duration delta) {
    _query.forEach((id, p, v) => integrate(p, v, delta));
  }
}

void main(List<String> args) => runtime.run(args, _QueryMovement.new, 'query2');
