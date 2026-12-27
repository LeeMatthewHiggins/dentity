import 'dart:convert';
import 'dart:io';

import 'verify_results.dart';

// For each width and workload, weighted hull checksums at 100k and 100.
const _checksums = {
  3: {
    'dense': (552285900813230, 221355350),
    'sparse': (580230892675970, 249916760),
    'excluded': (567810995306750, 237306410),
    'edits': (567810871938628, 237152410),
  },
  4: {
    'dense': (548235887313230, 217293200),
    'sparse': (579825925068140, 249509060),
    'excluded': (565785995306210, 235308680),
    'edits': (565785863351408, 235130820),
  },
  5: {
    'dense': (549585891813050, 218647520),
    'sparse': (579960905268770, 249624890),
    'excluded': (566461004306390, 235992860),
    'edits': (566460868546817, 235809728),
  },
};

final _cases = [
  for (final MapEntry(key: width, value: modes) in _checksums.entries)
    for (final MapEntry(key: mode, value: (full, small)) in modes.entries)
      (width, mode, full, small),
];

const _methods = {
  'manual': ('queries', 'manual'),
  'query': ('queries', 'query'),
  'group': ('queries', 'group'),
  'enttView': ('entt-queries', 'view'),
  'enttGroup': ('entt-queries', 'group'),
};

Iterable<(String, bool)> _order(bool smoke) sync* {
  for (final method in _methods.keys) {
    yield (method, false);
  }
  if (!smoke) {
    for (final method in _methods.keys.toList().reversed) {
      yield (method, true);
    }
  }
}

Future<List<String>> _run(String path, bool smoke) async {
  final lines = <String>[];
  for (final (method, reverse) in _order(smoke)) {
    final (binary, name) = _methods[method]!;
    final flags = [name, if (smoke) '--smoke', if (reverse) '--reverse'];
    stderr.writeln('Running $binary ${flags.join(' ')}');
    final executable = File('$path/$binary').absolute.path;
    final result = await Process.run(executable, flags);
    if (result.exitCode != 0) {
      throw ProcessException(
          executable, flags, result.stderr as String, result.exitCode);
    }
    lines.addAll(const LineSplitter().convert(result.stdout as String));
  }
  return lines;
}

typedef _Times = Map<(String, int, String, String), List<num>>;

int _visits(String mode, int count) => switch (mode) {
      'dense' => 270 * count,
      'sparse' => 27 * count,
      // One tag flips per smoke step, so the match count alternates.
      'edits' when count == 100 => 13465,
      _ => 135 * count,
    };

void _recordTimings(Map<String, dynamic> row, String context, _Times times,
    String method, int width, String mode) {
  num previous = 0;
  for (final field in ['p50Ms', 'p95Ms', 'p99Ms', 'maxMs']) {
    final value = row[field];
    if (value is! num || !value.isFinite || value < previous) {
      throw StateError('$context invalid $field');
    }
    previous = value;
    (times[(method, width, mode, field)] ??= []).add(value);
  }
}

void _validate(List<String> lines, bool smoke, Map<String, String> environment,
    _Times times) {
  final n = smoke ? 100 : 100000;
  if (lines.length != _cases.length * _order(smoke).length) {
    throw StateError('Incomplete comparison with ${lines.length} rows');
  }
  var index = 0;
  for (final (method, reverse) in _order(smoke)) {
    for (final (width, mode, checksum, small)
        in reverse ? _cases.reversed : _cases) {
      final row = jsonDecode(lines[index++]) as Map<String, dynamic>;
      final expected = {
        'entities': n,
        'method': method,
        'components': width,
        'mode': mode,
        'warmup': 30,
        'samples': 240,
        'reverse': reverse,
        'checksum': smoke ? small : checksum,
        'visits': _visits(mode, n),
      };
      final context = 'Row $index';
      verifyResult(row, expected,
          context: context,
          peer: method.startsWith('entt'),
          environment: environment);
      _recordTimings(row, context, times, method, width, mode);
    }
  }
}

String _median(List<num> values) {
  values.sort();
  final mid = values.length ~/ 2;
  return ((values[mid] + values[(values.length - 1) ~/ 2]) / 2)
      .toStringAsFixed(4);
}

void _report(List<String> paths) {
  final environment = <String, String>{};
  final times = <(String, int, String, String), List<num>>{};
  for (final path in paths) {
    _validate(File(path).readAsLinesSync(), false, environment, times);
  }
  for (final field in ['p50Ms', 'p95Ms', 'p99Ms']) {
    print(
        'Median $field across ${paths.length * 2} runs at 100,000 entities\n');
    print('| Components | Mode | ${_methods.keys.join(' | ')} |');
    print('| ---: | --- | ${'---: | ' * _methods.length}');
    for (final (width, mode, _, _) in _cases) {
      final values = [
        for (final method in _methods.keys)
          _median(times[(method, width, mode, field)]!)
      ];
      print('| $width | $mode | ${values.join(' | ')} |');
    }
    print('');
  }
}

// Run sequentially, reversing both program order and workload order.
// Emit the matrix only once all signatures and metadata have been verified.
Future<void> main(List<String> args) async {
  if (args.length >= 2 && args.first == '--report') {
    _report(args.sublist(1));
    return;
  }
  final smoke = switch (args) {
    [_] => false,
    [_, '--smoke'] => true,
    _ => throw ArgumentError('Expected BIN_DIR [--smoke] or --report FILE...'),
  };
  final lines = await _run(args.first, smoke);
  _validate(lines, smoke, {}, {});
  stdout.writeln(lines.join('\n'));
}
