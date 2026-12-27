part of '../world/world.dart';

/// A single entity lifetime. Safe to keep across ticks, ID reuse and resets.
///
/// Use [World.ref] when scheduling a callback. The token holds no reference to
/// its world. Repeated captures return the same object until the ID is freed.
final class EntityRef {
  final Entity _slot;
  EntityRef._(this._slot);

  /// Read committed data. Returns null for a missing component or entity.
  T? read<T extends Component>(World world) {
    final id = world.resolve(this);
    return id == null ? null : world.getComponent<T>(id);
  }

  Entity _require(World world) {
    if (!world.entityManager._owns(this)) {
      throw StateError('Expired entity or wrong world');
    }
    return _slot;
  }

  /// Update a live or pending entity. Expired and foreign references throw.
  void add(World world, Iterable<Component> components) {
    // A lazy iterable can itself flush a queue and recycle the ID.
    final batch = components.toList(growable: false);
    world.addComponents(_require(world), batch);
  }

  /// Remove component types. Expired and foreign references throw.
  void remove(World world, Iterable<Type> types) {
    final batch = types.toList(growable: false);
    world.removeComponents(_require(world), batch);
  }

  /// Request deletion. Expired and foreign references throw.
  void destroy(World world) => world.destroyEntity(_require(world));
}
