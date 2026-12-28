// Run separately from timing with the VM flags in ALLOCATIONS.md.
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'allocations.dart' show measureAllocations, profileWorkers;
import 'numeric.dart' show NumericWorkload, createWorkload;

const _stepUs = 8333;

Future<void> main(List<String> args, [SendPort? observer]) =>
    profileChurn(args, observer, createWorkload);

Future<void> profileChurn(List<String> args, SendPort? observer,
    NumericWorkload Function(String, int) prepare,
    {int warmup = 20, int samples = 20}) async {
  if (observer == null) {
    if (args.isEmpty ||
        args.first.startsWith('-') ||
        args.length > 2 ||
        (args.length == 2 && args.last != '--reverse')) {
      throw ArgumentError('Usage: churn_allocations METHOD [--reverse]');
    }
    const counts = [10000, 100000];
    return profileWorkers([
      for (final n in args.length == 1 ? counts : counts.reversed)
        ['$n', ...args],
    ]);
  }

  final count = int.parse(args[0]);
  final method = args[1];
  final workload = prepare(method, count);
  for (var tick = 0; tick < warmup; tick++) {
    workload.advance(tick);
  }
  _verify(workload, count, warmup);
  final allocation = await measureAllocations(
    observer,
    workload.advance,
    firstTick: warmup,
    steps: samples,
  );
  final checksum = _verify(workload, count, warmup + samples);
  stdout.writeln(jsonEncode({
    'mode': 'churnAllocations',
    'method': method,
    'dart': Platform.version.split(' ').first,
    'os': Platform.operatingSystem,
    'reverse': args.last == '--reverse',
    'movers': count,
    'replacedPerStep': workload.batch,
    'stepUs': _stepUs,
    'warmup': warmup,
    'samples': samples,
    'visits': workload.visits,
    'checksum': checksum,
    ...allocation,
  }));
}

int _verify(NumericWorkload workload, int count, int ticks) {
  final actual = workload.verify(ticks);
  // Calculate the expected sum independently in integer millionths. Each
  // batch is replaced before movement, including on its first tick.
  final batch = count ~/ 100;
  if (workload.batch != batch) {
    throw StateError('Expected $batch replacements, got ${workload.batch}');
  }
  var expected = 0;
  for (var slot = 0; slot < count; slot++) {
    final first = slot ~/ batch + 1;
    final birth = first > ticks ? 0 : first + (ticks - first) ~/ 100 * 100;
    final age = birth == 0 ? ticks : ticks - birth + 1;
    final velocityDifference = (slot % 53 + 1) - (slot % 31 - 16);
    expected += 2 * birth * 1000000 + velocityDifference * age * _stepUs;
  }
  if (actual != expected || workload.visits != count * ticks) {
    throw StateError('Wrong visits or checksum at tick $ticks: '
        '${workload.visits} visits, checksum $actual (expected $expected)');
  }
  return actual;
}
