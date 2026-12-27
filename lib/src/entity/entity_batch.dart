part of '../world/world.dart';

/// A fixed pool of component rows for a single [World].
///
/// Construct with [BatchOnWorld.entityBatch]. Each row can represent one
/// pending or live entity. Its ID becomes null on cancellation or committed
/// deletion, even if another entity immediately takes the same ID.
///
/// The batch reuses the original component instances. Reset their fields
/// after deletion has committed and before the next [spawn]. References to
/// those objects see subsequent updates. Use [World.ref] to track one entity
/// lifetime, or [World.createEntity] with new objects for independent data.
final class EntityBatch {
  EntityBatch._(this._manager, Iterable<Iterable<Component>> rows)
      : _rows = [for (final row in rows) _BatchRow(row)];

  final EntityManager _manager;
  final List<_BatchRow> _rows;

  /// Number of rows, including idle ones.
  int get length => _rows.length;

  /// Reserved or live ID at [index], or null when the row is idle.
  Entity? operator [](int index) => _rows[index].slot.id;

  /// The original components of a row, including while the row is idle.
  ///
  /// The list is unmodifiable. The objects are shared across lifetimes.
  /// Changes to a live entity's membership leave this template intact.
  List<Component> componentsAt(int index) => _rows[index].components;

  /// Queue rows from [start], inclusive, to [end], exclusive.
  ///
  /// Defaults to all rows. Each spawn restores the original component
  /// membership. Structural edits to a previous entity do not change the
  /// template. A busy row throws [StateError]. If a row fails, earlier
  /// reservations stay queued and their IDs remain accessible.
  void spawn({int start = 0, int? end}) {
    final stop = RangeError.checkValidRange(start, end, length);
    final manager = _manager;
    manager._checkHealthy();
    if (start == stop) return;
    final slots = manager._batchSlots ??= [];
    final direct = manager.runtimeType == EntityManager &&
        manager._defaultStorage &&
        manager._archetypeManager.runtimeType == ArchetypeManagerBigInt;
    for (var i = start; i < stop; i++) {
      final row = _rows[i];
      if (row.slot.id != null) {
        throw StateError('Row $i already has an entity');
      }
      final id =
          direct ? manager._reserve(row) : manager.createEntity(row.components);
      if (id >= slots.length) slots.length = manager._next.length;
      slots[id] = row.slot;
      row.slot.id = id;
    }
  }

  /// Queue deletion of the selected rows in order, ignoring idle rows.
  ///
  /// The same queue and flush boundaries apply as for [World.destroyEntity].
  /// Wait until deletion commits before reusing the rows.
  void destroy({int start = 0, int? end}) {
    final stop = RangeError.checkValidRange(start, end, length);
    _manager._checkHealthy();
    for (var i = start; i < stop; i++) {
      final id = _rows[i].slot.id;
      if (id != null) _manager.destroyEntity(id);
    }
  }
}

/// Reusable entity creation and destruction for a single world.
extension BatchOnWorld on World {
  /// Snapshots the rows and their membership once, retaining the components.
  /// Use separate mutable instances per row. No entity is created until
  /// [EntityBatch.spawn]. The rows can have different component types.
  EntityBatch entityBatch(Iterable<Iterable<Component>> rows) {
    _entityManager._checkHealthy();
    return EntityBatch._(_entityManager, rows);
  }
}

// Keep only a small lifetime cell in the manager. A live ID must not keep
// a discarded batch or its original component instances alive after edits.
final class _BatchSlot {
  Entity? id;
}

final class _BatchRow extends _Spawn {
  _BatchRow(Iterable<Component> input)
      : super(List<Component>.unmodifiable(input));

  final slot = _BatchSlot();
}
