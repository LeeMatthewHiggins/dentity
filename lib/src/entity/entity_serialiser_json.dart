import '../component/component_serialiser.dart';
import '../world/world.dart';
import 'entity_serialiser.dart';

class EntitySerialiserJson extends EntitySerialiser {
  static const String typeField = '_type';
  static const String componentsField = 'components';

  EntitySerialiserJson(
    super.entityManager,
    super.serializers,
  );

  @override
  EntityRepresentation serializeEntityComponents(
    Entity entity,
    Iterable<ComponentRepresentation> components,
  ) {
    final componentMap = <String, ComponentRepresentation>{};
    for (var component in components) {
      if (component is Map<String, dynamic>) {
        final type = component[typeField];
        if (type is String && type.isNotEmpty) {
          if (componentMap.containsKey(type)) {
            throw ArgumentError('Duplicate component tag $type');
          }
          componentMap[type] = component;
        } else {
          throw ArgumentError('Component missing or invalid $typeField field');
        }
      } else {
        throw ArgumentError(
            'Invalid component representation: expected Map<String, dynamic>');
      }
    }

    return {componentsField: componentMap};
  }

  @override
  Iterable<ComponentRepresentation> deserializeEntityComponents(
    EntityRepresentation data,
  ) {
    if (data is! Map<String, dynamic> || data[componentsField] is! Map) {
      throw ArgumentError('Expected an entity with a $componentsField map');
    }
    final components = data[componentsField] as Map;
    final result = <ComponentRepresentation>[];
    for (final entry in components.entries) {
      final tag = entry.key;
      final component = entry.value;
      if (tag is! String ||
          tag.isEmpty ||
          component is! Map<String, dynamic> ||
          component[typeField] != tag) {
        throw ArgumentError('Component key must match its $typeField string');
      }
      result.add(component);
    }
    return result;
  }
}
