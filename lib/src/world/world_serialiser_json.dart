import '../entity/entity_serialiser.dart';
import 'world_serialiser.dart';

class WorldSerialiserJson extends WorldSerialiser {
  static const String entitiesField = 'entities';

  WorldSerialiserJson(
    super.world,
    super.entitySerialiser,
  );

  @override
  WorldRepresentation serializeEntities(
    Iterable<EntityRepresentation> entities,
  ) {
    return {entitiesField: entities.toList()};
  }

  @override
  Iterable<EntityRepresentation> deserializeEntities(
    WorldRepresentation data,
  ) {
    if (data is! Map<String, dynamic>) {
      throw ArgumentError('Expected a world object');
    }
    final entities = data[entitiesField];
    if (entities is! List) {
      throw ArgumentError('Expected a world with an $entitiesField list');
    }
    if (entities.any((entity) => entity == null)) {
      throw ArgumentError('Expected a non-null representation for each entity');
    }
    return entities.cast<EntityRepresentation>();
  }
}
