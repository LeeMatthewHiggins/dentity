import '../component/component_serialiser.dart';
import '../world/world.dart';

typedef EntityRepresentation = Object;

abstract class EntitySerialiser {
  final EntityManager entityManager;
  late final EntityComponentsSerializer componentsSerializer;

  EntitySerialiser(
    this.entityManager,
    Map<Type, ComponentSerializer> serializers,
  ) {
    componentsSerializer = EntityComponentsSerializer(
      serializers,
    );
  }

  EntityRepresentation serializeEntity(Entity entity) {
    if (!entityManager.hasEntity(entity)) {
      throw StateError(
          'Cannot serialize entity $entity before creation or after removal');
    }
    final components = entityManager.componentManager.getComponents(entity);
    final serialisedComponents =
        componentsSerializer.serializeComponents(components);
    return serializeEntityComponents(entity, serialisedComponents);
  }

  EntityRepresentation serializeEntityComponents(
    Entity entity,
    Iterable<ComponentRepresentation> components,
  );

  Iterable<ComponentRepresentation> deserializeEntityComponents(
    EntityRepresentation data,
  );

  /// Decode components without allocating an entity ID or altering the world.
  List<Component> decodeEntity(EntityRepresentation data) {
    final registered = entityManager.componentManager.componentTypes;
    final types = <Type>{};
    final components = <Component>[];
    for (final component in componentsSerializer.deserializeComponents(
      deserializeEntityComponents(data),
    )) {
      final type = component.runtimeType;
      if (!registered.contains(type)) {
        throw ArgumentError('Unregistered component type $type');
      }
      if (!types.add(type)) {
        throw ArgumentError('Duplicate component type $type');
      }
      components.add(component);
    }
    return components;
  }

  /// Queue a new entity. Flush the world before reading its components.
  Entity deserializeEntity(EntityRepresentation data) =>
      entityManager.createEntity(decodeEntity(data));
}
