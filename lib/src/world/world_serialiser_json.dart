import 'package:dentity/dentity.dart';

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
    if (data is! Map<String, dynamic> || data[entitiesField] is! List) {
      throw ArgumentError('Expected a world with an $entitiesField list');
    }
    final entities = data[entitiesField] as List;
    if (entities.any((entity) => entity == null)) {
      throw ArgumentError('Expected a non-null representation for each entity');
    }
    return entities.cast<EntityRepresentation>();
  }
}
