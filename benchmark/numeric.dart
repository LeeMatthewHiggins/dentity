import 'package:dentity/dentity.dart';

import 'query.dart' as object;
import 'runtime.dart' as runtime;

export 'runtime.dart' show NumericWorkload;

final class _Point extends Vector2Component {
  _Point(this.slot, super.x, super.y);
  final int slot;

  @override
  _Point clone() => _Point(slot, x, y);
}

final class _Speed extends Vector2Component {
  _Speed(super.x, super.y);

  @override
  _Speed clone() => _Speed(x, y);
}

class PackedMotion extends runtime.Movement {
  @override
  Set<Type> get filterTypes => {_Point, _Speed};

  @override
  Map<Type, ComponentListFactory> columns(int capacity) => {
        _Point: () => PackedVector2List<_Point>(preallocateSize: capacity),
        _Speed: () => PackedVector2List<_Speed>(preallocateSize: capacity),
      };

  @override
  Component position(int slot, double x, double y) => _Point(slot, x, y);

  @override
  Component velocity(double x, double y) => _Speed(x, y);

  @override
  (int, double, double) readPosition(Entity id) {
    final p = world.getComponent<_Point>(id)!;
    return (p.slot, p.x, p.y);
  }

  late final _query = world.packedQuery2<_Point, _Speed>();

  @override
  void process(Duration delta) {
    visits +=
        _query.addScaled(delta.inMicroseconds / Duration.microsecondsPerSecond);
  }
}

// Control for the cost of storage alone, using the ordinary ordered query.
class _FieldMotion extends PackedMotion {
  late final _fields = world.query2<_Point, _Speed>();

  @override
  void process(Duration delta) {
    final dt = delta.inMicroseconds / Duration.microsecondsPerSecond;
    _fields.forEach((id, p, v) {
      p.x += v.x * dt;
      p.y += v.y * dt;
      visits++;
    });
  }
}

runtime.Movement Function() _movement(String method) => switch (method) {
      'packed' => PackedMotion.new,
      'packedFields' => _FieldMotion.new,
      _ => throw ArgumentError.value(method, 'method'),
    };

runtime.NumericWorkload createWorkload(String method, int movers) =>
    method == 'query2'
        ? object.createWorkload(method, movers)
        : runtime.prepareWorkload(movers, _movement(method)());

void main(List<String> args) {
  final method = args.contains('--fields') ? 'packedFields' : 'packed';
  runtime.run(args.where((arg) => arg != '--fields').toList(),
      _movement(method), method);
}
