import '../component/component_serialiser.dart';
import '../entity/entity_serialiser_json.dart';
import 'world.dart';
import 'world_serialiser_json.dart';

/// A snapshot of the application keys and local IDs for one save or restore.
///
/// Use [keyFor] in component serializers and [entityFor] in deserializers.
/// Rebuild the mapping after spawns, deletions or ID reuse.
final class WorldSaveKeys {
  /// The destination IDs by application key, in snapshot order.
  final Map<String, Entity> byKey;
  final Map<Entity, String> _byEntity;

  WorldSaveKeys._(Map<String, Entity> ids)
      : byKey = Map.unmodifiable(ids),
        _byEntity = {for (final entry in ids.entries) entry.value: entry.key};

  /// Reject links to pending or missing entities when saving.
  String keyFor(Entity id) =>
      _byEntity[id] ?? (throw ArgumentError.value(id, 'id', 'Unsaved entity'));

  /// Resolve a saved reference, including a forward or cyclic link.
  Entity entityFor(String key) =>
      byKey[key] ??
      (throw ArgumentError.value(key, 'key', 'Unknown reference'));
}

/// Optional JSON saves with stable keys and isolated replacement worlds.
///
/// For appending unversioned snapshots to a world, use [WorldSerialiserJson].
final class VersionedWorldCodec {
  /// The version of the envelope. Applications own their component schemas.
  static const currentVersion = 1;

  /// Called once per save or restore, after all entity keys are available.
  final Map<Type, ComponentSerializer> Function(WorldSaveKeys keys) serializers;

  const VersionedWorldCodec({required this.serializers});

  /// Save committed entities without flushing queues or running systems.
  ///
  /// [keyFor] must supply a unique, nonblank application key for each entity.
  /// Components without a serializer or serialized as null are transient.
  Map<String, Object> serialize(World world,
      {required String Function(Entity id) keyFor}) {
    final ids = <String, Entity>{};
    for (final id in world.entityManager.entities) {
      final key = _checkKey(keyFor(id), ids);
      ids[key] = id;
    }
    final codec = EntitySerialiserJson(
        world.entityManager, serializers(WorldSaveKeys._(ids)));
    return {
      'version': currentVersion,
      WorldSerialiserJson.entitiesField: [
        for (final entry in ids.entries)
          {
            'key': entry.key,
            ...(codec.serializeEntity(entry.value) as Map<String, dynamic>),
          },
      ],
    };
  }

  /// Restore into a dedicated, empty world returned by [createWorld].
  ///
  /// Use fresh storage, systems and components. Only replace the running world
  /// after this method returns. Discard the staging world on any failure.
  /// All entities are committed on success, without advancing the clock.
  ///
  /// [legacyKeyFor] opts into unversioned [WorldSerialiserJson] input. It
  /// receives each old entity record and must recover its application key.
  /// Unknown explicit versions are always rejected.
  ({World world, WorldSaveKeys keys}) restore(
    Object? data, {
    required World Function() createWorld,
    String Function(Map<String, dynamic> record)? legacyKeyFor,
  }) {
    final records = _readRecords(data, legacyKeyFor);
    final world = createWorld();
    final manager = world.entityManager;
    _requireEmptyStage(world);
    // Reserve actual slots rather than guessing IDs from the order on disk.
    // Adding to pending entities lets listeners see fully decoded components.
    final keys = WorldSaveKeys._({
      for (final key in records.keys) key: world.createEntity(const []),
    });
    final codec = EntitySerialiserJson(manager, serializers(keys));
    for (final entry in records.entries) {
      world.addComponents(
          keys.entityFor(entry.key), codec.decodeEntity(entry.value));
    }
    world.flushEntityQueues();
    if (world.hasPendingChanges ||
        manager.entityCount != records.length ||
        !keys.byKey.values.every(manager.hasEntity)) {
      throw StateError('Entity membership changed during restore');
    }
    return (world: world, keys: keys);
  }

  static Map<String, Map<String, dynamic>> _readRecords(
    Object? data,
    String Function(Map<String, dynamic> record)? legacyKeyFor,
  ) {
    if (data is! Map || data[WorldSerialiserJson.entitiesField] is! List) {
      throw ArgumentError('Expected a save with an entities list');
    }
    final legacy = !data.containsKey('version');
    if (legacy) {
      if (legacyKeyFor == null) {
        throw ArgumentError('Unversioned saves require legacyKeyFor');
      }
    } else if (data['version'] != currentVersion) {
      throw ArgumentError.value(data['version'], 'version', 'Unsupported save');
    }
    final records = <String, Map<String, dynamic>>{};
    for (final record in data[WorldSerialiserJson.entitiesField] as List) {
      if (record is! Map<String, dynamic> ||
          record[EntitySerialiserJson.componentsField] is! Map) {
        throw ArgumentError('Expected an entity with a components map');
      }
      final key =
          _checkKey(legacy ? legacyKeyFor!(record) : record['key'], records);
      records[key] = record;
    }
    return records;
  }

  static void _requireEmptyStage(World world) {
    if (world.entityManager.entityCount != 0 ||
        world.hasPendingChanges ||
        world.isProcessing ||
        world.hasFailed) {
      throw StateError('Restore requires an empty, idle staging world');
    }
  }

  static String _checkKey(Object? key, Map<String, Object?> assigned) {
    if (key is! String || key.trim().isEmpty || assigned.containsKey(key)) {
      throw ArgumentError.value(key, 'key', 'Expected a unique nonblank key');
    }
    return key;
  }
}
