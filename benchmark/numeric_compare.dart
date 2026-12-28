import 'dart:convert';
import 'dart:io';

/// A result label, precompiled executable and expected workload method.
final class NumericVariant {
  const NumericVariant(this.name, this.binary, this.method, [this.flag]);
  final String name;
  final String binary;
  final String method;
  final String? flag;
}

const enttVariants = [
  NumericVariant('enttView', 'entt', 'enttView'),
  NumericVariant('enttGroup', 'entt', 'enttGroup', '--group'),
];

// Reference checksums from results/ecs/desktop.jsonl, in forward order.
const _cases = [
  (10000, 'movement', 629549567010),
  (10000, 'statistics', 629549567010),
  (10000, 'churn', 4527609728756),
  (100000, 'movement', 6299397014040),
  (100000, 'statistics', 6299397014040),
  (100000, 'churn', 45278259992715),
];

Future<void> main(List<String> args) {
  return compareNumeric(args, 'numeric_compare.dart', const [
    NumericVariant('baseline', 'baseline', 'query2'),
    NumericVariant(
        'packedFieldsOnly', 'packed-only', 'packedFields', '--fields'),
    NumericVariant('packedOnly', 'packed-only', 'packed'),
    NumericVariant('queues', 'queues', 'query2'),
    NumericVariant('optimizedObjects', 'optimized-objects', 'query2'),
    NumericVariant('combinedFields', 'combined', 'packedFields', '--fields'),
    NumericVariant('combined', 'combined', 'packed'),
    ...enttVariants,
  ]);
}

/// Run sequentially. Emit the matrix only when both passes are complete.
Future<void> compareNumeric(
    List<String> args, String script, List<NumericVariant> variants) async {
  if (args.length != 1) {
    throw ArgumentError('Usage: $script BIN_DIRECTORY');
  }
  final directory = Directory(args.single).absolute;
  final environment = <String, String>{};
  final output = StringBuffer();
  for (final reverse in [false, true]) {
    for (final variant in reverse ? variants.reversed : variants) {
      final flags = [
        if (variant.flag case final option?) option,
        if (reverse) '--reverse',
      ];
      stderr.writeln('Running ${[variant.binary, ...flags].join(' ')}');
      final result =
          await Process.run('${directory.path}/${variant.binary}', flags);
      if (result.exitCode != 0) {
        throw ProcessException(
            variant.binary, flags, result.stderr as String, result.exitCode);
      }
      final lines = const LineSplitter().convert(result.stdout as String);
      _validate(lines, variant, reverse, environment, output);
    }
  }
  stdout.write(output);
}

void _validate(List<String> lines, NumericVariant variant, bool reverse,
    Map<String, String> environment, StringBuffer output) {
  final peer = variant.binary == 'entt';
  final cases = [
    for (final c in reverse ? _cases.reversed : _cases)
      if (!peer || c.$2 != 'statistics') c,
  ];
  if (lines.length != cases.length) {
    throw StateError(
        '${variant.name} returned ${lines.length} rows, expected ${cases.length}');
  }
  for (final (i, line) in lines.indexed) {
    final (count, mode, checksum) = cases[i];
    final row = jsonDecode(line) as Map<String, dynamic>;
    final expected = {
      'method': variant.method,
      'reverse': reverse,
      'movers': count,
      'mode': mode,
      'stepUs': 8333,
      'warmup': 30,
      'samples': 240,
      'replacedPerStep': mode == 'churn' ? count ~/ 100 : 0,
      'visits': count * 270,
      'checksum': checksum,
    };
    final context = '${variant.name} row ${i + 1}';
    for (final MapEntry(:key, :value) in expected.entries) {
      if (row[key] != value) {
        throw StateError('$context expected $key=$value, got ${row[key]}');
      }
    }
    _checkMetadata(row, peer, context, environment);
    _checkTimings(row, context);
    output.writeln(jsonEncode({...row, 'variant': variant.name}));
  }
}

void _checkMetadata(Map<String, dynamic> row, bool peer, String context,
    Map<String, String> environment) {
  final fields = peer ? ['os', 'entt', 'compiler'] : ['os', 'dart'];
  for (final field in fields) {
    final value = row[field];
    if (value is! String ||
        value.isEmpty ||
        (environment[field] ??= value) != value) {
      throw StateError('$context missing or inconsistent $field');
    }
  }
}

void _checkTimings(Map<String, dynamic> row, String context) {
  for (final key in ['meanMs', 'p50Ms', 'p95Ms', 'p99Ms', 'maxMs']) {
    final value = row[key];
    if (value is! num || !value.isFinite || value < 0) {
      throw StateError('$context invalid $key');
    }
  }
  if (row['over120Hz'] case int n when n >= 0 && n <= 240) return;
  throw StateError('$context invalid over120Hz');
}
