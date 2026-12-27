part of '../world/world.dart';

/// Data stored by concrete runtime type. Queries never call [compareTo].
abstract class Component extends Object implements Comparable {
  /// Copy this component for a clone or prefab. Copy mutable children too.
  Component clone();
}

typedef ComponentListFactory = SparseList<Component> Function();

abstract class ComponentManagerListener {
  void onComponentAdded(Entity entity, Component component);
  void onComponentWillRemove(Entity entity, Component component);
  void onComponentReplaced(
    Entity entity,
    Component oldComponent,
    Component newComponent,
  );
}

abstract class ComponentManagerReadOnlyInterface {
  Iterable<Type> get componentTypes;
  T? getComponent<T extends Component>(Entity entity);
  Iterable<Component> getComponents(Entity entity);
  Component? getComponentByType(Type componentType, Entity entity);
  bool hasComponent<T>(Entity entity);
  bool hasComponentByType(Entity entity, Type type);
  Iterable<T> getComponentsOfType<T extends Component>();
}

abstract class ComponentManagerInterface
    extends ComponentManagerReadOnlyInterface {
  void addComponents(Entity entity, Iterable<Component> components);
  void removeAllComponents(Entity entity);
  void removeComponentsByType(Entity entity, Iterable<Type> componentTypes);
  void removeComponentByType<T extends Component>(Entity entity);
}

class ComponentManager
    implements ComponentManagerInterface, ComponentManagerListener {
  static final _owners = Expando<bool>();
  final Map<Type, SparseList<Component>> _componentArrays = {};
  late final List<SparseList<Component>?> _indexedComponentArrays;
  final Map<Type, int> _typeIndexCache = {};
  late ArchetypeManagerInterface _archetypeManager;
  ArchetypeManagerInterface get archetypeManager => _archetypeManager;
  final List<ComponentManagerListener> _observers = [];

  ComponentManager({
    Map<Type, ComponentListFactory> componentArrayFactories = const {},
    required ArchetypeManagerInterface Function(Iterable<Type>)
        archetypeManagerFactory,
  }) {
    _archetypeManager = archetypeManagerFactory(componentArrayFactories.keys);

    final maxIndex = componentArrayFactories.keys
        .map((type) => _archetypeManager.getTypeIndex(type) ?? -1)
        .fold<int>(-1, (max, index) => index > max ? index : max);

    _indexedComponentArrays = List.filled(maxIndex + 1, null);

    for (var entry in componentArrayFactories.entries) {
      final list = entry.value();
      if (_owners[list] == true || list.isNotEmpty) {
        throw ArgumentError('Provide a fresh, empty column for ${entry.key}');
      }
      _owners[list] = true;
      _componentArrays[entry.key] = list;
      final index = _archetypeManager.getTypeIndex(entry.key);
      if (index != null) {
        _indexedComponentArrays[index] = list;
        _typeIndexCache[entry.key] = index;
      }
    }
  }

  /// Direct access to a registered component column, or null if unregistered.
  /// Use this column for reads. Structural writes must go through the entity
  /// manager to update live views and keep changes safe during system runs.
  @pragma('vm:prefer-inline')
  SparseList<Component>? getComponentArray(Type type) {
    final index = _archetypeManager.getTypeIndex(type);
    if (index != null && index < _indexedComponentArrays.length) {
      return _indexedComponentArrays[index];
    }
    return _componentArrays[type];
  }

  @pragma('vm:prefer-inline')
  @override
  T? getComponent<T extends Component>(Entity entity) {
    final index = _typeIndexCache[T];
    if (index != null) {
      return _indexedComponentArrays[index]?[entity] as T?;
    }
    return _componentArrays[T]?[entity] as T?;
  }

  @override
  Iterable<Component> getComponents(Entity entity) sync* {
    for (var componentArray in _componentArrays.values) {
      final component = componentArray[entity];
      if (component != null) yield component;
    }
  }

  @pragma('vm:prefer-inline')
  @override
  Component? getComponentByType(Type componentType, Entity entity) =>
      getComponentArray(componentType)?[entity];

  @override
  Iterable<T> getComponentsOfType<T extends Component>() {
    final componentArray = getComponentArray(T);
    if (componentArray == null) {
      return [];
    }
    return componentArray.values.cast<T>();
  }

  @override
  Iterable<Type> get componentTypes => _componentArrays.keys;

  @pragma('vm:prefer-inline')
  @override
  bool hasComponentByType(Entity entity, Type type) =>
      getComponentArray(type)?[entity] != null;

  @pragma('vm:prefer-inline')
  @override
  bool hasComponent<T>(Entity entity) => hasComponentByType(entity, T);

  /// Check an entire batch before changing any component values. Fixed-size
  /// contiguous stores reject out-of-range IDs before another store can write.
  void validateComponents(Entity entity, Iterable<Component> components) {
    if (entity < 0) throw RangeError.value(entity, 'entity');
    for (final component in components) {
      final array = _componentArrays[component.runtimeType];
      if (array == null) {
        throw ArgumentError(
            'No factory found for component type ${component.runtimeType}');
      }
      if (array is ContiguousSparseList<Component> &&
          entity >= array.capacity) {
        array.ensureCapacity(entity);
      }
    }
  }

  @override
  void addComponents(Entity entity, Iterable<Component> components) {
    final batch = components is List<Component>
        ? components
        : components.toList(growable: false);
    validateComponents(entity, batch);
    _writeComponents(entity, batch);
  }

  // No prior value is needed in default storage without listeners.
  void _writeDirect(Entity id, List<Component> batch) {
    if (_observers.isNotEmpty) return _writeComponents(id, batch);
    for (var i = 0; i < batch.length; i++) {
      final component = batch[i];
      _componentArrays[component.runtimeType]![id] = component;
    }
  }

  // The entity manager preflights the entire batch before queueing it.
  void _writeComponents(Entity entity, List<Component> batch) {
    for (final component in batch) {
      final array = _componentArrays[component.runtimeType]!;
      final previous = array[entity];
      array[entity] = component;
      if (previous != null) {
        onComponentReplaced(entity, previous, component);
      } else {
        onComponentAdded(entity, component);
      }
    }
  }

  List<SparseList<Component>> _columnsFor(Archetype mask) {
    final types = _archetypeManager.getComponentTypes(mask).toSet();
    // Preserve registration order for component observers, even when a
    // custom archetype manager returns types in a different order.
    return [
      for (final entry in _componentArrays.entries)
        if (types.contains(entry.key)) entry.value
    ];
  }

  @override
  void removeAllComponents(Entity entity) =>
      _clearColumns(entity, _componentArrays.values);

  void _clearOccupied(Entity id, List<SparseList<Component>> columns) {
    if (_observers.isNotEmpty) return _clearColumns(id, columns);
    for (var i = 0; i < columns.length; i++) {
      columns[i].remove(id);
    }
  }

  void _clearColumns(Entity entity, Iterable<SparseList<Component>> columns) {
    for (final componentArray in columns) {
      final component = componentArray[entity];
      if (component == null) {
        continue;
      }
      onComponentWillRemove(entity, component);
      componentArray.remove(entity);
    }
  }

  @override
  void removeComponentsByType(Entity entity, Iterable<Type> componentTypes) {
    final types =
        componentTypes is Set<Type> ? componentTypes : componentTypes.toSet();
    for (final type in types) {
      if (!_componentArrays.containsKey(type)) {
        throw ArgumentError('No component store for $type');
      }
    }
    _removeValidated(entity, types);
  }

  void _removeValidated(Entity entity, Iterable<Type> types) {
    for (final type in types) {
      final componentArray = _componentArrays[type]!;
      final component = componentArray[entity];
      if (component == null) {
        continue;
      }
      onComponentWillRemove(entity, component);
      componentArray.remove(entity);
    }
  }

  @override
  void removeComponentByType<T extends Component>(Entity entity) {
    final componentArray = getComponentArray(T);
    if (componentArray == null) {
      throw ArgumentError('Component type not found in entity ($entity)');
    }
    final component = componentArray[entity];
    if (component == null) {
      return;
    }
    onComponentWillRemove(entity, component);
    componentArray.remove(entity);
  }

  @override
  void onComponentAdded(Entity entity, Component component) {
    for (var observer in _observers) {
      observer.onComponentAdded(entity, component);
    }
  }

  @override
  void onComponentWillRemove(Entity entity, Component component) {
    for (var observer in _observers) {
      observer.onComponentWillRemove(entity, component);
    }
  }

  @override
  void onComponentReplaced(
    Entity entity,
    Component oldComponent,
    Component newComponent,
  ) {
    for (var observer in _observers) {
      observer.onComponentReplaced(
        entity,
        oldComponent,
        newComponent,
      );
    }
  }
}
