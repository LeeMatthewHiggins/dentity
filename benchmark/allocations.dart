// Run in the standalone Dart VM. The observer lives in another isolate group
// so parsing the service's large JSON responses stays out of the measurements.
import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:io';
import 'dart:isolate';

import 'mixed.dart' show mixedCases, runMixed;

typedef _Json = Map<String, dynamic>;

/// A fresh isolate group per workload avoids carrying nursery pressure across
/// cases. VM service HTTP responses are decoded in this separate group.
Future<void> profileWorkers(Iterable<List<String>> workers) async {
  final server =
      await Service.controlWebServer(enable: true, silenceOutput: true);
  final uri = server.serverUri;
  if (uri == null) throw StateError('Run with the Dart VM, without AOT');
  final http = HttpClient()..findProxy = (_) => 'DIRECT';
  try {
    for (final args in workers) {
      await _runWorker(args, http, uri);
    }
  } finally {
    http.close(force: true);
    await Service.controlWebServer(enable: false, silenceOutput: true);
  }
}

Future<void> _runWorker(List<String> args, HttpClient http, Uri uri) async {
  final port = ReceivePort();
  final worker = await Isolate.spawnUri(Platform.script, args, port.sendPort,
      onExit: port.sendPort, onError: port.sendPort);
  try {
    final id = Service.getIsolateId(worker)!;
    await for (final event in port) {
      if (event == null) break;
      if (event case [SendPort reply, String action]) {
        reply.send(await _snapshot(http, uri, id, action));
      } else {
        throw StateError('Benchmark isolate failed: $event');
      }
    }
  } finally {
    worker.kill(priority: Isolate.immediate);
    port.close();
  }
}

Future<Map<String, int>> _snapshot(
    HttpClient http, Uri service, String id, String action) async {
  // The internal variant also exposes both generations' collection counters.
  final uri =
      service.resolve('_getAllocationProfile').replace(queryParameters: {
    'isolateId': id,
    if (action == 'reset') 'reset': 'true',
    if (action != 'sample') 'gc': 'true',
  });
  final request = await http.getUrl(uri);
  final response = await request.close();
  final json = jsonDecode(await utf8.decoder.bind(response).join()) as _Json;
  if (json['error'] != null) throw StateError(json['error'].toString());
  return _totals(json['result'] as _Json);
}

// Diagnostic counts for the lifecycle benchmark. The VM service includes
// compiler and profiler traffic in the aggregate totals.
const _tracked = [
  '_Spawn',
  '_SpawnLayout',
  '_BatchRow',
  '_BatchSlot',
  '_Point',
  '_Speed',
  'Position',
  'Velocity',
  '_List',
  '_GrowableList',
];

Map<String, int> _totals(_Json profile) {
  final members = (profile['members'] as List).cast<_Json>();
  int sum(String field, [String? name]) => members
      .where((m) => name == null || m['class']['name'] == name)
      .fold(0, (total, m) => total + (m[field] as int));
  return {
    'youngCollections': profile['_heaps']['new']['collections'] as int,
    'oldCollections': profile['_heaps']['old']['collections'] as int,
    'allocatedBytes': sum('accumulatedSize'),
    'allocatedObjects': sum('instancesAccumulated'),
    'heapUsage': profile['memoryUsage']['heapUsage'] as int,
    'listBytes':
        sum('bytesCurrent', '_List') + sum('bytesCurrent', '_GrowableList'),
    'tokenBytes': sum('bytesCurrent', 'EntityRef'),
    'tokens': sum('instancesCurrent', 'EntityRef'),
    for (final name in _tracked) name: sum('instancesAccumulated', name),
  };
}

Future<Map<String, int>> snapshot(SendPort observer, String action) async {
  final reply = ReceivePort();
  observer.send([reply.sendPort, action]);
  try {
    return await reply.first as Map<String, int>;
  } finally {
    reply.close();
  }
}

/// Profile consecutive synchronous simulation steps in a [profileWorkers]
/// isolate. Run setup, warmup and correctness checks outside this function.
Future<Map<String, num>> measureAllocations(
  SendPort observer,
  void Function(int tick) advance, {
  required int firstTick,
  required int steps,
}) async {
  if (steps < 1) throw RangeError.value(steps, 'steps', 'Must be positive');
  final start = await snapshot(observer, 'reset');
  for (var i = 0; i < steps; i++) {
    advance(firstTick + i);
  }
  final end = await snapshot(observer, 'sample');
  return {
    ..._allocationDelta(start, end, steps),
    'warmHeapBytes': start['heapUsage']!,
    for (final name in _tracked) 'instances:$name': end[name]! - start[name]!,
  };
}

Map<String, num> _allocationDelta(
    Map<String, int> start, Map<String, int> end, int steps) {
  // The Dart 3.12 VM reports current heap totals in its accumulated
  // fields even after reset. Deltas count allocations only without a GC.
  int delta(String key) => end[key]! - start[key]!;
  if (delta('youngCollections') != 0 || delta('oldCollections') != 0) {
    throw StateError('GC changed the VM counters: $start -> $end');
  }
  final bytes = delta('allocatedBytes');
  final objects = delta('allocatedObjects');
  if (bytes <= 0 || objects <= 0) {
    throw StateError('VM allocation counters unavailable');
  }
  return {
    'collections': delta('youngCollections') + delta('oldCollections'),
    'allocatedBytes': bytes,
    'allocatedObjects': objects,
    'bytesPerStep': bytes / steps,
    'objectsPerStep': objects / steps,
  };
}

Future<void> main(List<String> args, [SendPort? observer]) async {
  if (observer == null) {
    return profileWorkers([
      for (final (count, types) in mixedCases(args))
        ['$count', '$types', ...args],
    ]);
  }
  late Map<String, int> start, end;
  await runZoned(
    () => runMixed(
      args.skip(2).toList(),
      onlyCase: (int.parse(args[0]), int.parse(args[1])),
      samples: 20,
      afterWarmup: (_, __) async {
        start = await snapshot(observer, 'reset');
      },
      beforeVerify: (_, __) async {
        end = await snapshot(observer, 'sample');
      },
    ),
    zoneSpecification: ZoneSpecification(print: (_, __, ___, line) {
      final row = jsonDecode(line) as _Json;
      row.removeWhere((key, _) => key.endsWith('Ms') || key == 'over120Hz');
      stdout.writeln(jsonEncode({
        ...row,
        'mode': 'mixedAllocations',
        ..._allocationDelta(start, end, row['samples'] as int),
      }));
    }),
  );
}
