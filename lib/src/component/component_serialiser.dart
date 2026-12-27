import 'package:dentity/dentity.dart';

typedef ComponentRepresentation = Object;

abstract class ComponentSerializer<T> {
  ComponentRepresentation? serialize(T component);
  T deserialize(ComponentRepresentation data);
  bool canSerialize(Object component);
  bool canDeserialize(ComponentRepresentation data);
}

class EntityComponentsSerializer {
  final Map<Type, ComponentSerializer> _serializers;

  /// Snapshot the registrations so reads and writes use the same codecs.
  EntityComponentsSerializer(Map<Type, ComponentSerializer> serializers)
      : _serializers = Map.unmodifiable(serializers);

  /// A missing serializer or a null result marks a transient component.
  ComponentRepresentation? serializeComponent(Component component) {
    final serializer = _serializers[component.runtimeType];
    if (serializer == null) return null;
    if (!serializer.canSerialize(component)) {
      throw ArgumentError('Serializer rejected ${component.runtimeType}');
    }
    return serializer.serialize(component);
  }

  Iterable<ComponentRepresentation> serializeComponents(
      Iterable<Component> components) {
    return components
        .map(serializeComponent)
        .where((c) => c != null)
        .cast<ComponentRepresentation>();
  }

  /// Exactly one serializer must accept the input. Its output must have
  /// the concrete component type used as its registration key.
  Component deserializeComponent(ComponentRepresentation data) {
    MapEntry<Type, ComponentSerializer>? match;
    for (final entry in _serializers.entries) {
      if (!entry.value.canDeserialize(data)) continue;
      if (match != null) {
        throw ArgumentError(
            'Both ${match.key} and ${entry.key} serializers accepted the input');
      }
      match = entry;
    }
    if (match == null) {
      throw ArgumentError('No serializer found for $data');
    }
    final result = match.value.deserialize(data);
    if (result is! Component || result.runtimeType != match.key) {
      throw ArgumentError(
          'Expected a ${match.key} component, got ${result.runtimeType}');
    }
    return result;
  }

  Iterable<Component> deserializeComponents(
    Iterable<ComponentRepresentation> data,
  ) {
    return data.map(deserializeComponent);
  }
}
