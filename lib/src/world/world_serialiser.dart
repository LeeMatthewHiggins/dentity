import '../entity/entity_serialiser.dart';
import 'world.dart';

typedef WorldRepresentation = Object;

abstract class WorldSerialiser {
  final EntityManager _entityManager;
  final EntitySerialiser _entitySerialiser;

  WorldSerialiser(World world, this._entitySerialiser)
      : _entityManager = world.entityManager {
    if (!identical(_entityManager, _entitySerialiser.entityManager)) {
      throw ArgumentError('The entity serializer belongs to another world');
    }
  }

  /// Decode the entire snapshot before queueing any entities. A malformed
  /// record leaves the creation queue untouched. Returned IDs are allocated
  /// in snapshot order and become readable after [World.flushEntityQueues].
  ///
  /// Normal allocation rules still apply after decoding. If fixed storage
  /// fills up, previously queued entities remain in the world.
  Iterable<Entity> deserialize(WorldRepresentation data) {
    final decoded = deserializeEntities(data)
        .map(_entitySerialiser.decodeEntity)
        .toList(growable: false);
    return decoded.map(_entityManager.createEntity).toList(growable: false);
  }

  /// Capture committed components only. Pending creations, IDs, system state
  /// and world time are not included. Flush first to include queued changes.
  WorldRepresentation serialize() {
    return serializeEntities(
      _entityManager.entities.map(_entitySerialiser.serializeEntity),
    );
  }

  WorldRepresentation serializeEntities(
    Iterable<EntityRepresentation> entities,
  );

  Iterable<EntityRepresentation> deserializeEntities(
    WorldRepresentation data,
  );
}
