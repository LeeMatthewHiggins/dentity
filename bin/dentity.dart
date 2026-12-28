import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'src/scene.dart' as scene;

const _entities = 4;
const _steps = 4;
const _maxEntities = 100000;
const _maxSteps = 10000;
const _maxVisits = 10000000;
const _templates = {
  'motion': 'Move each entity with query2 and a callback.',
  'packed': 'Move vectors in packed columns with packedQuery2 and addScaled.',
};
const _common = ['--help', '--json'];
const _commands = {
  'describe': _common,
  'generate': ['--template', '--output', '--force', ..._common],
  'simulate': ['--template', '--entities', '--steps', ..._common],
};
const _usage = '''Usage: dart run dentity:dentity COMMAND [options]

  describe [--json]
  generate --template motion|packed --output PATH [--force] [--json]
  simulate --template motion|packed [--entities N] [--steps N] [--json]

Generate a runnable .dart file. Use --force to replace a regular file.
Simulate $_entities movers over $_steps steps by default. Counts are positive
integers up to $_maxEntities entities, $_maxSteps steps and $_maxVisits total visits.
Use --help with any command. Use --json for machine-readable output.''';
const _description = {
  'name': 'dentity',
  'commands': _commands,
  'templates': _templates,
  'usage': _usage,
  'defaults': {'entities': _entities, 'steps': _steps},
  'limits': {
    'maxEntities': _maxEntities,
    'maxSteps': _maxSteps,
    'maxVisits': _maxVisits,
  },
};

Future<void> main(List<String> arguments) async {
  final json = arguments.contains('--json');
  try {
    final result = await _run(arguments);
    stdout.writeln(json ? jsonEncode(result) : _summary(result));
  } catch (error) {
    exitCode = error is FormatException ? 64 : 1;
    final message = error is FormatException ? error.message : error.toString();
    stderr.writeln(json
        ? jsonEncode({'error': message, 'exitCode': exitCode})
        : 'dentity: $message');
  }
}

String _summary(Map<String, Object> result) {
  if (result.containsKey('usage')) return _usage;
  if (result.containsKey('output')) return 'Wrote ${result['output']}';
  return const JsonEncoder.withIndent('  ').convert(result);
}

Future<Map<String, Object>> _run(List<String> args) async {
  if (args.isEmpty) return _description;
  final command = args.first == '--help' ? 'describe' : args.first;
  final flags = _parse(command, args.skip(1).iterator);
  if (command == 'describe' || flags.containsKey('--help')) return _description;
  final name = flags['--template'];
  if (name == null || !_templates.containsKey(name)) {
    throw const FormatException(
        'Choose --template motion or --template packed.');
  }
  return command == 'generate'
      ? _generate(name, flags)
      : _simulate(name, flags);
}

Future<Map<String, Object>> _generate(
    String name, Map<String, String> flags) async {
  final path = flags['--output'];
  if (path == null || !path.endsWith('.dart')) {
    throw const FormatException('Supply --output with a .dart file path.');
  }
  _write(path, await _starter(name), force: flags.containsKey('--force'));
  return {'template': name, 'output': path};
}

Map<String, Object> _simulate(String name, Map<String, String> flags) {
  final entities = _count(flags, '--entities', _entities, _maxEntities);
  final steps = _count(flags, '--steps', _steps, _maxSteps);
  if (entities * steps > _maxVisits) {
    throw const FormatException('Use at most $_maxVisits entity visits.');
  }
  final run = name == 'motion' ? scene.motion : scene.packed;
  return run(entities, steps);
}

Map<String, String> _parse(String command, Iterator<String> args) {
  final allowed = _commands[command];
  if (allowed == null) {
    throw FormatException('Unknown command "$command". Try --help.');
  }
  final flags = <String, String>{};
  while (args.moveNext()) {
    final flag = args.current;
    if (!allowed.contains(flag)) {
      throw FormatException('Unknown $command option "$flag".');
    }
    if (flags.containsKey(flag)) {
      throw FormatException('Duplicate option "$flag".');
    }
    if (_common.contains(flag) || flag == '--force') {
      flags[flag] = '';
    } else {
      if (!args.moveNext() || args.current.startsWith('--')) {
        throw FormatException('Missing value for $flag.');
      }
      flags[flag] = args.current;
    }
  }
  return flags;
}

int _count(Map<String, String> flags, String option, int fallback, int max) {
  final text = flags[option];
  if (text == null) return fallback;
  final count = int.tryParse(text, radix: 10);
  if (count == null || count < 1 || count > max) {
    throw FormatException('$option must be an integer from 1 to $max.');
  }
  return count;
}

// Resolve source parts through the package even when pub runs a snapshot.
Future<String> _starter(String name) async {
  final library = await Isolate.resolvePackageUri(
      Uri.parse('package:dentity/dentity.dart'));
  if (library == null) throw StateError('Cannot locate the dentity package.');
  String source(String part) =>
      File.fromUri(library.resolve('../bin/src/$part.dart'))
          .readAsLinesSync()
          .where((line) => !line.startsWith('part '))
          .join('\n')
          .replaceAll('\n\n\n', '\n\n')
          .trim();

  return """import 'dart:convert';

${source('scene')}

${source(name)}

void main() => print(jsonEncode($name($_entities, $_steps)));
""";
}

void _write(String path, String source, {required bool force}) {
  final file = File(path);
  final type = FileSystemEntity.typeSync(path, followLinks: false);
  final create = type == FileSystemEntityType.notFound;
  if (!create && type != FileSystemEntityType.file) {
    throw FileSystemException(
        'Expected a regular file, refusing to follow links', path);
  }
  if (!create && !force) {
    throw FileSystemException(
        'Already exists. Use --force to replace it', path);
  }
  // Staging prevents writes through links and avoids truncating
  // the previous file if the write fails.
  file.parent.createSync(recursive: true);
  final staging = file.parent.createTempSync('.dentity-');
  try {
    final draft = File.fromUri(staging.uri.resolve('starter.dart'));
    draft.writeAsStringSync(source);
    if (create) file.createSync(exclusive: true);
    draft.renameSync(path);
  } finally {
    staging.deleteSync(recursive: true);
  }
}
