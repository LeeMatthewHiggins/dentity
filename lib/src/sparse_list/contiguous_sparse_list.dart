import 'dart:typed_data';

import 'package:dentity/dentity.dart';

const int _defaultPreallocateSize = 16384;
const int _defaultGrowStep = 8192;

/// Direct indexing with an independent set of occupied IDs.
///
/// A positive `growStep` is the allocation unit. Growth doubles capacity
/// when possible, rounding up to a whole unit. Use zero for fixed storage.
class ContiguousSparseList<T> extends SparseList<T> {
  late List<T?> _data;
  // Intrusive insertion order: slot zero is the list head/tail. Entity n
  // occupies slot n + 1. Links avoid hash-table rebuilds during recycling.
  late Uint32List _next;
  late Uint32List _previous;
  int _size = 0;
  int _revision = 0;
  bool _occupied(int slot) => _next[slot] != 0 || _previous[0] == slot;

  final int _growStep;

  ContiguousSparseList({
    int preallocateSize = _defaultPreallocateSize,
    int growStep = _defaultGrowStep,
  }) : _growStep = growStep {
    RangeError.checkNotNegative(growStep, 'growStep');
    RangeError.checkNotNegative(preallocateSize, 'preallocateSize');
    _data = List<T?>.filled(preallocateSize, null);
    _next = Uint32List(preallocateSize + 1);
    _previous = Uint32List(preallocateSize + 1);
  }

  /// Reserve the slot for [index] without adding an item.
  ///
  /// Throws [StateError] if fixed storage cannot accommodate this ID.
  void ensureCapacity(int index) {
    if (index < 0) throw RangeError.value(index, 'index');
    if (index < _data.length) return;

    if (_growStep == 0) {
      throw StateError(
        'Cannot grow list beyond preallocated size ${_data.length}. '
        'Attempted to access index $index. '
        'Set growStep > 0 to allow growth.',
      );
    }

    final doubled = _data.length * 2;
    final last = index < doubled ? doubled - 1 : index;
    final newSize = (last ~/ _growStep + 1) * _growStep;
    if (newSize <= index) throw RangeError.value(index, 'index');
    _next = Uint32List(newSize + 1)..setAll(0, _next);
    _previous = Uint32List(newSize + 1)..setAll(0, _previous);
    _data = List<T?>.filled(newSize, null)..setRange(0, _data.length, _data);
  }

  @pragma('vm:prefer-inline')
  @override
  void operator []=(int index, T component) {
    if (index >= _data.length) ensureCapacity(index);
    _data[index] = component;
    final slot = index + 1;
    if (_occupied(slot)) return;
    final tail = _previous[0];
    _next[tail] = slot;
    _previous[slot] = tail;
    _previous[0] = slot;
    _size++;
    _revision++;
  }

  @pragma('vm:prefer-inline')
  @override
  T? operator [](int index) {
    if (index < 0 || index >= _data.length) return null;
    return _data[index];
  }

  @override
  void remove(int index) {
    if (index < 0 || index >= _data.length) return;
    final slot = index + 1;
    if (!_occupied(slot)) return;
    _next[_previous[slot]] = _next[slot];
    _previous[_next[slot]] = _previous[slot];
    _next[slot] = _previous[slot] = 0;
    _data[index] = null;
    _size--;
    _revision++;
  }

  @override
  Iterable<int> get indices sync* {
    final revision = _revision;
    for (var slot = _next[0]; slot != 0; slot = _next[slot]) {
      yield slot - 1;
      if (_revision != revision) throw ConcurrentModificationError(this);
    }
  }

  @override
  Iterable<T> get values => indices.map((index) => _data[index] as T);

  @override
  void clear() {
    while (_size > 0) {
      remove(_next[0] - 1);
    }
  }

  @override
  Iterator<T> get iterator => values.iterator;

  @override
  int get length => _size;

  @override
  bool contains(Object? element) {
    for (final index in indices) {
      if (_data[index] == element) return true;
    }
    return false;
  }

  @override
  T elementAt(int index) {
    if (index >= length) throw RangeError.index(index, this);
    return values.elementAt(index);
  }

  @override
  List<T> toList({bool growable = true}) => values.toList(growable: growable);

  @override
  Set<T> toSet() => values.toSet();

  @override
  String toString() => values.toString();

  int get capacity => _data.length;

  /// Whether IDs at or above [capacity] cannot be stored.
  bool get isFixedLength => _growStep == 0;
}
