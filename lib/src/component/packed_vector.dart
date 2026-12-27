part of '../world/world.dart';

/// A pair of double-precision fields that can live in a [PackedVector2List].
///
/// Give each role a distinct subclass (for example Position and Velocity).
/// Implement [clone] by copying [x], [y] and any extra fields. Keep the
/// inherited accessors so object reads and packed math see the same values.
abstract class Vector2Component extends Component {
  Vector2Component(double x, double y)
      : _x = x,
        _y = y;

  double _x;
  double _y;
  PackedVector2List? _store;
  int _offset = 0;

  /// First coordinate, shared with the packed column while attached.
  @pragma('vm:prefer-inline')
  double get x {
    final store = _store;
    return store == null ? _x : store._xy[_offset];
  }

  @pragma('vm:prefer-inline')
  set x(double value) {
    final store = _store;
    if (store == null) {
      _x = value;
    } else {
      store._xy[_offset] = value;
    }
  }

  /// Second coordinate, shared with the packed column while attached.
  @pragma('vm:prefer-inline')
  double get y {
    final store = _store;
    return store == null ? _y : store._xy[_offset + 1];
  }

  @pragma('vm:prefer-inline')
  set y(double value) {
    final store = _store;
    if (store == null) {
      _y = value;
    } else {
      store._xy[_offset + 1] = value;
    }
  }

  void _detach() {
    final values = _store!._xy;
    _x = values[_offset];
    _y = values[_offset + 1];
    _store = null;
  }

  @override
  int compareTo(covariant Vector2Component other) {
    final order = x.compareTo(other.x);
    return order == 0 ? y.compareTo(other.y) : order;
  }
}

/// Entity-indexed pairs of doubles. Two consecutive lanes hold one vector.
///
/// Normal column and query reads return the original component instance.
/// Removing or replacing it detaches the object with its last coordinates.
/// Each instance can occupy only one packed slot at a time. Holding a
/// reference to an attached vector also keeps its column alive.
final class PackedVector2List<T extends Vector2Component>
    extends ContiguousSparseList<T> {
  PackedVector2List({super.preallocateSize = 64, super.growStep = 256}) {
    _resize();
  }

  late Float64List _xy;
  late Float64x2List _vectors;
  late Uint32List _occupiedWords;

  void _resize() {
    _xy = Float64List(2 * capacity);
    _vectors = _xy.buffer.asFloat64x2List();
    _occupiedWords = Uint32List((capacity + 31) ~/ 32);
  }

  @override
  void ensureCapacity(int index) {
    final oldCapacity = capacity;
    super.ensureCapacity(index);
    if (capacity == oldCapacity) return;
    final old = _xy;
    final words = _occupiedWords;
    _resize();
    _xy.setAll(0, old);
    _occupiedWords.setAll(0, words);
  }

  @override
  void operator []=(int index, T component) {
    final old = super[index];
    if (identical(old, component)) return;
    if (component._store != null) {
      throw StateError('Clone a vector before attaching it to another slot');
    }
    super[index] = component;
    old?._detach();
    final offset = 2 * index;
    _xy[offset] = component._x;
    _xy[offset + 1] = component._y;
    component._offset = offset;
    component._store = this;
    _occupiedWords[index >> 5] |= 1 << (index & 31);
  }

  @override
  void remove(int index) {
    final old = super[index];
    if (old == null) return;
    old._detach();
    _occupiedWords[index >> 5] &= ~(1 << (index & 31));
    super.remove(index);
  }
}

/// A bound pair of packed vector columns. [entities] preserves view order.
/// The bulk operation is independent per entity and has no user callbacks.
final class PackedQuery2<A extends Vector2Component,
    B extends Vector2Component> {
  PackedQuery2._(this.entities, this._target, this._source, bool filtered)
      : _useMasks = !filtered &&
            entities.runtimeType == EntityView &&
            entities._entityManager.runtimeType == EntityManager &&
            entities._entityManager._archetypeManager.runtimeType ==
                ArchetypeManagerBigInt;

  final bool _useMasks;
  final EntityView entities;
  final PackedVector2List<A> _target;
  final PackedVector2List<B> _source;

  // Two inlined groups per iteration keep eight independent vector pairs
  // in flight. Partial words use the mask below and never touch a hole.
  @pragma('vm:prefer-inline')
  static void _addFour(
      Float64x2List target, Float64x2List source, Float64x2 factor, int i) {
    target[i] += source[i] * factor;
    target[i + 1] += source[i + 1] * factor;
    target[i + 2] += source[i + 2] * factor;
    target[i + 3] += source[i + 3] * factor;
  }

  // Custom managers can narrow the set of matches beyond slot occupancy.
  int _addMatching(Float64x2 factor) {
    var visits = 0;
    final manager = entities._entityManager._componentManager;
    for (final id in entities) {
      _target._vectors[id] += _source._vectors[id] * factor;
      manager._signal(id, A);
      visits++;
    }
    return visits;
  }

  /// For every matching ID, add the source multiplied by [scale] to the
  /// target. Returns the number updated. Pending creations are excluded.
  int addScaled(double scale) {
    entities._entityManager._checkHealthy();
    final factor = Float64x2.splat(scale);
    final storage = entities._entityManager._componentManager;
    if (!_useMasks || (storage._observers.isNotEmpty && storage._tracks(A))) {
      return _addMatching(factor);
    }
    final left = _target._occupiedWords;
    final right = _source._occupiedWords;
    final count = left.length < right.length ? left.length : right.length;
    final target = _target._vectors;
    final source = _source._vectors;
    var visits = 0;
    for (var word = 0; word < count; word++) {
      var bits = left[word] & right[word];
      final first = word << 5;
      if (bits == 0xffffffff) {
        for (int i = first; i < first + 32; i += 8) {
          _addFour(target, source, factor, i);
          _addFour(target, source, factor, i + 4);
        }
        visits += 32;
      } else {
        while (bits != 0) {
          final i = first + bits.bitLength - 1;
          target[i] = target[i] + source[i] * factor;
          bits &= ~(1 << (i & 31));
          visits++;
        }
      }
    }
    return visits;
  }
}

/// Bind a numeric pair once and reuse it across growth and entity recycling.
extension PackedVectorsOnWorld on World {
  PackedVector2List<T> _packed<T extends Vector2Component>() {
    final store = _componentManager.getComponentArray(T);
    if (store is PackedVector2List<T>) return store;
    throw ArgumentError('Register $T with PackedVector2List<$T>');
  }

  /// Bind two [PackedVector2List] stores for bulk updates. The first type
  /// is the destination. As with `world.query2`, pass `autoFlush: false`
  /// to read committed state only. With [exclude], use the filtered view
  /// instead of the two-column occupancy mask.
  PackedQuery2<A, B>
      packedQuery2<A extends Vector2Component, B extends Vector2Component>(
          {Set<Type> exclude = const {}, bool autoFlush = true}) {
    final target = _packed<A>();
    final source = _packed<B>();
    final filtered = exclude.isNotEmpty;
    return PackedQuery2._(
        viewForTypes({A, B}, exclude: exclude, autoFlush: autoFlush),
        target,
        source,
        filtered);
  }
}
