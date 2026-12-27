part of 'world.dart';

// Custom storage can synthesize fresh proxies on every read.
bool _canIndex<T extends Component>(SparseList<Component> store) {
  final type = store.runtimeType;
  return type == (ContiguousSparseList<T>) ||
      type == (ContiguousSparseList<Component>) ||
      type == (SimpleSparseList<T>) ||
      type == (SimpleSparseList<Component>) ||
      store is PackedVector2List;
}

// One optional index per matched archetype. Groups sharing a component share
// the same dense column. A component object lives in its original ID slot,
// so group creation never reorders ordinary views, packed data or public IDs.
final class _DenseRows {
  _DenseRows(this._manager, _Bucket bucket) {
    for (final id in bucket) {
      add(id);
    }
  }

  final EntityManager _manager;
  final ids = <Entity>[];
  final _byType = <Type, _DenseColumn<Component>>{};
  final _columns = <_DenseColumn<Component>>[];

  List<T> bind<T extends Component>(SparseList<Component> source) {
    final cached = _byType[T];
    if (cached != null) return cached.values as List<T>;
    final column = _DenseColumn<T>(source, ids);
    _byType[T] = column;
    _columns.add(column);
    return column.values;
  }

  void add(Entity id) {
    var offsets = _manager._denseOffsets;
    if (offsets == null || id >= offsets.length) {
      final grown = Int32List(_manager._next.length);
      if (offsets != null) grown.setAll(0, offsets);
      _manager._denseOffsets = offsets = grown;
    }
    offsets[id] = ids.length;
    ids.add(id);
    for (final column in _columns) {
      column.add(id);
    }
  }

  // Swap the final row into the hole in every column. A slot is only in one
  // bucket at a time, so all buckets can share a single reverse index.
  void remove(Entity id) {
    final offsets = _manager._denseOffsets!;
    final row = offsets[id];
    final last = ids.removeLast();
    if (last != id) {
      ids[row] = last;
      offsets[last] = row;
    }
    for (final column in _columns) {
      column.remove(row);
    }
  }

  // Replacing a component need not change the archetype.
  void refresh(Entity id) {
    final row = _manager._denseOffsets![id];
    for (final column in _columns) {
      column.refresh(row, id);
    }
  }
}

final class _DenseColumn<T extends Component> {
  _DenseColumn(this.source, List<Entity> ids)
      : values = <T>[for (final id in ids) source[id] as T];

  final SparseList<Component> source;
  final List<T> values;

  void add(Entity id) => values.add(source[id] as T);

  void refresh(int row, Entity id) => values[row] = source[id] as T;

  void remove(int row) {
    final last = values.removeLast();
    if (row != values.length) values[row] = last;
  }
}

/// Manage the extra reference columns created by dense groups.
extension GroupStorageOnWorld on World {
  /// Release cached dense rows, for example when changing scenes.
  /// Existing groups rebuild their rows on the next traversal.
  /// Call between steps, outside any iteration.
  void releaseGroupStorage() {
    if (isProcessing) {
      throw StateError('Cannot release group storage during a step');
    }
    for (final bucket in _entityManager._buckets) {
      bucket._dense = null;
    }
    _entityManager._denseOffsets = null;
  }
}
