/// An entity component system for Dart and Flutter.
///
/// Start with [World.create] or register individual stores in [WorldBuilder].
/// Run [World.process] from your simulation clock. Keep an [EntityView] for
/// live IDs or bind [Query2] through [Query6] for typed callbacks. Use
/// [Group2] through [Group6] when traversal order is unimportant.
/// [ChangesOnWorld.trackChanges] collects changed lifetimes per consumer.
///
/// For bulk 2D motion, register two [Vector2Component] types with
/// [PackedVector2List] and bind a [PackedQuery2] once per system.
///
/// Use [BatchOnWorld.entityBatch] to reuse a fixed pool of component rows.
/// Wait for deletion to commit before resetting a row for its next lifetime.
///
/// Capture [World.ref] before scheduling a delayed callback. Use
/// [VersionedWorldCodec] when entities in a save refer to each other.
library;

export 'src/component/component_serialiser.dart';
export 'src/entity/entity_factory.dart';
export 'src/entity/entity_serialiser.dart';
export 'src/entity/entity_serialiser_json.dart';
export 'src/sparse_list/sparse_list.dart';
export 'src/sparse_list/contiguous_sparse_list.dart';
export 'src/sparse_list/simple_sparse_list.dart';
export 'src/world/world.dart';
export 'src/world/world_serialiser.dart';
export 'src/world/world_serialiser_json.dart';
export 'src/archetype/archetype.dart';
export 'src/archetype/archetype_manager_big_int.dart';
export 'src/stats/stats.dart';
export 'src/world/versioned_world_codec.dart';
