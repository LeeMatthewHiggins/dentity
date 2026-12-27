part of 'world.dart';

/// Register each concrete type with its own fresh column.
///
/// Reuse the builder across resets. Pass new system instances to each [build].
final class WorldBuilder {
  final Map<Type, ComponentListFactory> _factories = {};

  /// Defaults to growable contiguous storage. For rare components, pass
  /// a factory such as `SimpleSparseList<Shield>.new`.
  void register<T extends Component>({SparseList<T> Function()? storage}) {
    if (T == Component || T == Never || _factories.containsKey(T)) {
      throw ArgumentError.value(T, 'T', 'Expected a new concrete component');
    }
    _factories[T] = () {
      final column = storage?.call() ??
          ContiguousSparseList<T>(preallocateSize: 64, growStep: 256);
      // Dart allows a factory to return a store for a narrower subtype.
      // Such a store could reject a valid T only after the simulation starts.
      if (column.elementType != T) {
        throw ArgumentError(
            'Expected storage for $T, got ${column.elementType}');
      }
      return column;
    };
  }

  /// Create an independent world. All factories run before systems attach.
  World build({Iterable<System> systems = const [], bool enableStats = false}) {
    final storage = ComponentManager(
      componentArrayFactories: Map.of(_factories),
      archetypeManagerFactory: ArchetypeManagerBigInt.new,
    );
    return World(storage, EntityManager(storage), systems.toList(),
        enableStats: enableStats);
  }
}

/// A live column. Component fields remain mutable, membership is read-only.
final class ComponentColumn<T extends Component> {
  final SparseList<Component> _column;
  ComponentColumn._(this._column);

  /// The current component, or null when this ID is absent.
  @pragma('vm:prefer-inline')
  T? operator [](Entity entity) => _column[entity] as T?;

  /// Number of occupied slots.
  int get length => _column.length;

  /// IDs in the storage implementation's iteration order.
  Iterable<Entity> get ids => _column.indices.map((id) => id);

  /// Components in the same order as [ids].
  Iterable<T> get values => _column.values.map((value) => value as T);
}
