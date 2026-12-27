import 'dart:isolate';

import 'churn_allocations.dart' show profileChurn;
import 'lifecycle.dart' show createWorkload;

Future<void> main(List<String> args, [SendPort? observer]) =>
    profileChurn(args, observer, createWorkload, warmup: 120, samples: 100);
