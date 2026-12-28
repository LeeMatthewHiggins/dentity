@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

Future<ProcessResult> _dart(List<String> args) =>
    Process.run(Platform.resolvedExecutable, args);

Map<String, dynamic> _success(ProcessResult result) {
  expect(result.exitCode, 0, reason: result.stderr as String);
  expect(result.stderr, isEmpty);
  return jsonDecode(result.stdout as String) as Map<String, dynamic>;
}

Future<Map<String, dynamic>> _cli(List<String> args, {int code = 0}) async {
  final result = await _dart(['run', 'bin/dentity.dart', ...args, '--json']);
  if (code == 0) return _success(result);
  expect(result.exitCode, code, reason: args.join(' '));
  expect(result.stdout, isEmpty);
  final error = jsonDecode(result.stderr as String) as Map<String, dynamic>;
  expect(error, {
    'exitCode': code,
    'error': allOf(isA<String>(), isNotEmpty),
  });
  return error;
}

String _output() {
  final temp = Directory.systemTemp.createTempSync('dentity-cli-');
  addTearDown(() => temp.deleteSync(recursive: true));
  return '${temp.path}/bin/ships.dart';
}

void main() {
  test('executable describes the available flags and templates', () async {
    final info =
        _success(await _dart(['run', 'dentity:dentity', 'describe', '--json']));
    expect(info['commands']['generate'],
        containsAll(['--template', '--output', '--force']));
    expect(
        info['commands']['simulate'], containsAll(['--entities', '--steps']));
    expect(info['templates'].keys, unorderedEquals(['motion', 'packed']));
    final help = await _dart(['run', 'bin/dentity.dart', '--help']);
    expect(help.exitCode, 0);
    expect(help.stdout, contains(info['usage']));
  });

  for (final name in ['motion', 'packed']) {
    test('$name visits only movers and removes the beacon', () async {
      final result = await _cli(
          ['simulate', '--template', name, '--entities', '65', '--steps', '7']);
      expect(result, {
        'template': name,
        'entities': 65,
        'steps': 7,
        'stepMs': 250,
        'visits': 455,
        'sumX': 2535,
        'sumY': -227.5,
        'liveAfterCleanup': 65,
      });
    });

    test('standalone $name starter reproduces the default simulation',
        () async {
      final path = _output();
      final result =
          await _cli(['generate', '--template', name, '--output', path]);
      expect(result, {'template': name, 'output': path});
      final generated = _success(
          await _dart(['--packages=.dart_tool/package_config.json', path]));
      expect(generated, await _cli(['simulate', '--template', name]));
    });
  }

  test('usage errors are reported only on stderr', () async {
    for (final args in [
      ['unknown'],
      ['describe', '--force'],
      ['generate', '--template', 'motion'],
      ['generate', '--template', 'motion', '--output', 'data.txt'],
      ['simulate', '--template'],
      ['simulate', '--template', 'unknown'],
      ['simulate', '--template', 'motion', '--steps', '1', '--steps', '2'],
      ['simulate', '--template', 'packed', '--steps', '0'],
      ['simulate', '--template', 'motion', '--entities', '1.5'],
      ['simulate', '--template', 'packed', '--entities', '100001'],
      ['simulate', '--template', 'motion', '--steps', '10001'],
      [
        'simulate',
        '--template',
        'packed',
        '--entities',
        '100000',
        '--steps',
        '101'
      ],
    ]) {
      await _cli(args, code: 64);
    }
  });

  test('existing files require --force', () async {
    final file = File(_output())
      ..createSync(recursive: true)
      ..writeAsStringSync('keep');
    final args = ['generate', '--template', 'motion', '--output', file.path];
    await _cli(args, code: 1);
    expect(file.readAsStringSync(), 'keep');
    await _cli([...args, '--force']);
    expect(file.readAsStringSync(), contains('world.query2'));
  });

  test('generation rejects symlinks including dangling links', () async {
    final link = Link(_output());
    final target = File('${link.path}.target');
    link.createSync(target.path, recursive: true);
    final args = ['generate', '--template', 'packed', '--output', link.path];
    await _cli(args, code: 1);
    expect(target.existsSync(), isFalse);
    target.writeAsStringSync('keep');
    await _cli([...args, '--force'], code: 1);
    expect(target.readAsStringSync(), 'keep');
  },
      skip: Platform.isWindows
          ? 'Creating links may require extra permissions.'
          : null);
}
