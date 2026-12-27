import 'dart:convert';
import 'dart:io';

typedef _Run = ({String binary, String revision, String method});
typedef _Row = Map<String, dynamic>;

/// Run precompiled programs one at a time, then reverse both orders.
/// Keep compilation, input checks and result aggregation outside timed steps.
Future<void> main(List<String> args) async {
  if (args.isEmpty || args.length > 2) {
    throw ArgumentError('Usage: compare.dart BIN_DIRECTORY [--tecs]');
  }
  final cases = _cases(args.length == 2);
  if (args.length == 2 && args.last != '--tecs') {
    throw ArgumentError('Unknown option ${args.last}');
  }
  final signatures = <String, String>{};
  for (final reverse in [false, true]) {
    for (final run in reverse ? cases.reversed : cases) {
      final rows = await _execute(args.first, run, reverse);
      _check(rows, run, reverse, signatures);
      for (final row in rows) {
        stdout.writeln(jsonEncode({'revision': run.revision, ...row}));
      }
    }
  }
}

Future<List<_Row>> _execute(String directory, _Run run, bool reverse) async {
  final options = [
    if (run.method == 'enttGroup') '--group',
    if (reverse) '--reverse',
  ];
  stderr.writeln('Running ${run.binary} ${options.join(' ')}');
  final result = await Process.run('$directory/${run.binary}', options);
  if (result.exitCode != 0) throw StateError('${run.binary}: ${result.stderr}');
  return const LineSplitter()
      .convert(result.stdout as String)
      .map((line) => jsonDecode(line) as _Row)
      .toList();
}

void _check(
    List<_Row> rows, _Run run, bool reverse, Map<String, String> known) {
  final expected = _workloads(run);
  for (final row in rows) {
    final key = "${row['movers']}/${row['mode']}/${row['types'] ?? 0}";
    if (!expected.remove(key) ||
        row['method'] != run.method ||
        row['reverse'] != reverse) {
      throw StateError('Unexpected case $key in ${run.binary}');
    }
    final signature = jsonEncode([
      for (final field in const [
        'stepUs',
        'samples',
        'warmup',
        'replacedPerStep',
        'visits',
        'tagVisits',
        'checksum',
        'systems',
        'burstEvery',
        'taggedPerStep'
      ])
        row[field],
    ]);
    if ((known[key] ??= signature) != signature) {
      throw StateError('Work or results differ in ${run.binary} for $key');
    }
  }
  if (expected.isNotEmpty) throw StateError('Missing cases $expected');
}

List<_Run> _cases(bool tecs) => [
      for (final variant in ['runtime', 'query', 'mixed'])
        for (final revision in ['pr10', 'optimized'])
          (
            binary: '$revision-$variant',
            revision: revision,
            method: variant == 'runtime' ? 'getComponent' : 'query2'
          ),
      for (final peer in ['dartemis', 'ecsly'])
        (binary: peer, revision: 'peer', method: peer),
      for (final method in ['enttView', 'enttGroup'])
        (binary: 'entt', revision: 'peer', method: method),
      if (tecs) (binary: 'tecs', revision: 'peer', method: 'tecs'),
    ];

Set<String> _workloads(_Run run) => <String>{
      for (final n in [10000, 100000])
        if (run.binary.endsWith('-mixed'))
          for (final types in [8, 32, 128]) '$n/mixed/$types'
        else ...[
          '$n/movement/0',
          '$n/churn/0',
          if (run.revision != 'peer') '$n/statistics/0',
        ],
    };
