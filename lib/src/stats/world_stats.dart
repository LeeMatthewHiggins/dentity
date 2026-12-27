import 'package:dentity/src/stats/archetype_stats.dart';
import 'package:dentity/src/stats/entity_stats.dart';
import 'package:dentity/src/stats/system_stats.dart';

class WorldStats {
  final EntityStats entities;
  final ArchetypeStats archetypes;
  final Map<String, SystemStats> _systems = {};
  int _frameCount = 0;
  Duration _worldTime = Duration.zero;

  WorldStats()
      : entities = EntityStats(),
        archetypes = ArchetypeStats();

  int get frameCount => _frameCount;
  Duration get worldTime => _worldTime;

  List<SystemStats> get systems => _systems.values.toList();

  SystemStats getOrCreateSystemStats(String systemName) {
    return _systems.putIfAbsent(systemName, () => SystemStats(systemName));
  }

  void setFrameCount(int count) {
    _frameCount = count;
  }

  void setWorldTime(Duration time) {
    _worldTime = time;
  }

  void reset() {
    entities.reset();
    // Active entity, queue and archetype sizes are live gauges.
    for (var system in _systems.values) {
      system.reset();
    }
    _frameCount = 0;
    _worldTime = Duration.zero;
  }

  WorldStatsSnapshot snapshot() {
    return WorldStatsSnapshot(
      entities: entities.snapshot(),
      archetypes: archetypes.snapshot(),
      systems: Map.unmodifiable(Map.fromEntries(
        _systems.entries.map((e) => MapEntry(e.key, e.value.snapshot())),
      )),
      frameCount: _frameCount,
      worldTime: _worldTime,
    );
  }

  @override
  String toString() => _describeStats('WorldStats', frameCount, worldTime,
      entities, archetypes, _systems.values);
}

class WorldStatsSnapshot {
  final EntityStatsSnapshot entities;
  final ArchetypeStatsSnapshot archetypes;
  final Map<String, SystemStatsSnapshot> systems;
  final int frameCount;
  final Duration worldTime;

  const WorldStatsSnapshot({
    required this.entities,
    required this.archetypes,
    required this.systems,
    required this.frameCount,
    required this.worldTime,
  });

  @override
  String toString() => _describeStats('WorldStatsSnapshot', frameCount,
      worldTime, entities, archetypes, systems.values);
}

String _describeStats(String label, int frameCount, Duration worldTime,
    Object entities, Object archetypes, Iterable<Object> systems) {
  final buffer = StringBuffer();
  buffer.writeln('$label:');
  buffer.writeln('  Frames: $frameCount');
  buffer.writeln(
      '  World Time: ${(worldTime.inMicroseconds / 1e6).toStringAsFixed(3)}s');
  buffer.writeln('  $entities');
  buffer.writeln('  $archetypes');
  if (systems.isNotEmpty) {
    buffer.writeln('  Systems:');
    for (final system in systems) {
      buffer.writeln('    $system');
    }
  }
  return buffer.toString();
}
