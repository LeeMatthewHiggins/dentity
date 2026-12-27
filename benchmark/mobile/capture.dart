import 'dart:convert';
import 'dart:io';

const _app = 'dev.megasprite.bench.dentity_mixed_probe';

Future<String> _adb(List<String> args) async {
  final result = await Process.run(Platform.environment['ADB'] ?? 'adb', args);
  if (result.exitCode != 0) {
    throw StateError(
        'adb ${args.first} failed: ${result.stderr} ${result.stdout}');
  }
  return result.stdout.toString().trim();
}

/// Run one comparison in a fresh app process. Read only this process's Flutter
/// output, without clearing the device log or changing any device settings.
Future<void> main(List<String> args) async {
  if (args.isNotEmpty && (args.length != 1 || args.single != '--reverse')) {
    throw ArgumentError('Usage: capture.dart [--reverse]');
  }
  final reverse = args.isNotEmpty;
  await _adb([
    'shell',
    'am',
    'start',
    '-S',
    '-W',
    '-n',
    '$_app/.MainActivity',
    '--es',
    'route',
    reverse ? '/reverse' : '/forward',
  ]);
  final pid = int.parse(await _adb(['shell', 'pidof', _app]));
  final deadline = DateTime.now().add(const Duration(minutes: 5));
  while (DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(seconds: 2));
    final log = await _adb([
      'logcat',
      '-d',
      '--pid=$pid',
      '-v',
      'raw',
      'flutter:I',
      '*:S',
    ]);
    if (log.contains('DENTITY_ERROR')) throw StateError(log);
    if (!log.contains('DENTITY_DONE')) continue;
    const prefix = 'DENTITY_ROW ';
    final rows = const LineSplitter()
        .convert(log)
        .where((line) => line.contains(prefix))
        .map((line) => line.substring(line.indexOf(prefix) + prefix.length))
        .toList();
    _verify(rows, reverse);
    stdout.writeln(rows.join('\n'));
    return;
  }
  throw StateError('No completion marker for Android process $pid');
}

void _verify(List<String> rows, bool reverse) {
  final order = reverse ? ['optimized', 'pr10'] : ['pr10', 'optimized'];
  final cases = [
    for (final count in [10000, 100000])
      for (final types in [8, 32, 128]) (count, types),
  ];
  if (rows.length != cases.length * 2) {
    throw StateError('Expected ${cases.length * 2} rows, got ${rows.length}');
  }
  final workloads = reverse ? cases.reversed.toList() : cases;
  for (final (i, workload) in workloads.indexed) {
    final a = _counters(rows[i], order.first, reverse, workload);
    final b = _counters(rows[i + cases.length], order.last, reverse, workload);
    if (a != b) throw StateError('Mismatched visits or checksum for $workload');
  }
}

String _counters(
    String row, String revision, bool reverse, (int, int) workload) {
  final data = jsonDecode(row) as Map<String, dynamic>;
  if (data['revision'] != revision ||
      data['reverse'] != reverse ||
      (data['movers'], data['types']) != workload) {
    throw StateError('Unexpected comparison order in $row');
  }
  return jsonEncode([data['visits']!, data['tagVisits']!, data['checksum']!]);
}
