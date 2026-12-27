/// An entity component system for Dart and Flutter.
///
/// Create a [World] with World.create, register concrete component types
/// and call World.process from the simulation clock. An [EntityView] tracks
/// live IDs. [Query2] binds two component columns for repeated updates.
library;

export 'src/component/component.dart';
export 'src/component/component_serialiser.dart';
export 'src/entity/entity.dart';
export 'src/entity/entity_view.dart';
export 'src/entity/entity_factory.dart';
export 'src/entity/entity_serialiser.dart';
export 'src/entity/entity_serialiser_json.dart';
export 'src/sparse_list/sparse_list.dart';
export 'src/sparse_list/contiguous_sparse_list.dart';
export 'src/sparse_list/simple_sparse_list.dart';
export 'src/world/world.dart';
export 'src/world/world_serialiser.dart';
export 'src/world/world_serialiser_json.dart';
export 'src/system.dart';
export 'src/archetype/archetype.dart';
export 'src/archetype/archetype_manager_big_int.dart';
export 'src/stats/stats.dart';
