# Migration guides

## From 1.9.x to 2.0

Existing components can keep `clone` and `compareTo`. The three-argument
`World` constructor still works. Typed queries and packed storage are optional.

1. **Check setup.** Import the public library. Several internal files are
   now parts of another Dart library. Register every component used in a
   filter exactly once. Give each world fresh managers, systems and empty
   stores. The world copies the list of systems at construction.
2. **Check custom storage.** Stores that extend `SparseList<T>` inherit
   `elementType`. Direct implementations must add `Type get elementType => T;`.
   Read columns through `world.column<T>()` and change membership through
   `world.addComponents` or `world.removeComponents`.
3. **Check update order.** Field changes are immediate. A system's membership
   edits to live entities become visible to the next system. Spawns wait
   for the next creation flush. Move explicit flushes outside systems.
   Wrap edits during external iteration in `world.edit`. If a step fails,
   rebuild from known state. See [lifecycle and recovery](https://github.com/LeeMatthewHiggins/dentity/blob/v2.0.0/docs/lifecycle.md).
4. **Check existing saves.** Flush before saving to include pending changes.
   Register all serializers before constructing the codec. Ensure that
   `canSerialize` accepts the component, each JSON key matches its `_type`
   and exactly one decoder returns the registered concrete type.
   World loads validate all records through `EntitySerialiser.decodeEntity`
   before allocating IDs. Move custom decoding from `deserializeEntity` to
   `decodeEntity` if it needs to run during a world load.
5. **Check statistics.** Reset now preserves live gauges. Read `activeCount`
   for current population and `totalCreated` for creations since reset.

## From 1.8.x and earlier

In 1.9, `EntitySystem.processEntity` receives a `ComponentManagerReadOnlyInterface` as its second parameter. This replaces the old `EntityComposition` and the type-to-list map used in 1.5. Read components with `manager.getComponent<T>(id)` or `view.getComponent<T>(id)`. A one-entity callback can still use the [quick start component types](../README.md#move-an-entity).

```dart
class MoveOne extends EntitySystem {
  @override
  Set<Type> get filterTypes => const {Position, Velocity};

  @override
  void processEntity(
    Entity id,
    ComponentManagerReadOnlyInterface manager,
    Duration delta,
  ) {
    final p = manager.getComponent<Position>(id)!;
    final v = manager.getComponent<Velocity>(id)!;
    p.x += v.dx * delta.inMicroseconds / Duration.microsecondsPerSecond;
  }
}
```
