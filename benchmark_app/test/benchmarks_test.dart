import 'package:benchmark_app/benchmarks.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('creation and removal complete their queued operations', () {
    final created = Benchmarks.creation(entityCount: 8, enableStats: true);
    expect(created.stats!.entities.totalCreated, 8);
    expect(created.stats!.entities.activeCount, 8);
    expect(created.stats!.entities.creationQueueSize, 0);
    final removed = Benchmarks.removal(entityCount: 8, enableStats: true);
    expect(removed.stats!.entities.totalCreated, 0);
    expect(removed.stats!.entities.totalDestroyed, 8);
    expect(removed.stats!.entities.deletionQueueSize, 0);
    expect(removed.stats!.entities.activeCount, 0);
  });

  test('recycling excludes setup and movement updates', () {
    final result = Benchmarks.recycling(entityCount: 8);
    final stats = result.stats!;
    expect(result.operations, 16);
    expect(stats.frameCount, 0);
    expect(stats.entities.totalCreated, 8);
    expect(stats.entities.totalDestroyed, 8);
    expect(stats.entities.activeCount, 8);
    expect(stats.entities.recycledCount, 8);
  });

  test('processing and stats overhead count only measured iterations', () {
    final movement =
        Benchmarks.processing(entityCount: 4, runTimes: 3, enableStats: true);
    final overhead = Benchmarks.statsOverhead(entityCount: 4, runTimes: 3);
    for (final result in [movement, overhead]) {
      expect(result.operations, 12);
      expect(result.stats!.frameCount, 3);
      expect(result.stats!.systems.single.totalEntitiesProcessed, 12);
      expect(result.stats!.entities.totalCreated, 0);
      expect(result.stats!.entities.activeCount, 4);
    }
  });

  test('mixed runs count real visits after structural changes', () {
    final mixed = Benchmarks.mixedWorkload(runTimes: 16);
    final stats = mixed.stats!;
    expect(mixed.entityCount, 18);
    expect(stats.entities.activeCount, mixed.entityCount);
    // 9 movers on frames 0–9, 19 on 10–14 and 18 on frame 15.
    const visits = 9 * 10 + 19 * 5 + 18;
    expect(stats.systems.single.totalEntitiesProcessed, visits);
    expect(mixed.operations, 20 + 2 + 4 + visits);
  });
}
