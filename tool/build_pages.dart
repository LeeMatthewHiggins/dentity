import 'dart:convert';
import 'dart:io';

const site = 'build/pages/dentity';
const runner = 'build/pages_runner';
const templates = 'tool/pages';
const examples = {
  'dentity_example': (
    'Movement and snapshots',
    'Move a ship for 250 ms, save its position and restore it without velocity.',
  ),
  'safe_updates': (
    'Safe entity updates',
    'Queue a hit, replace the target and see why the new ship stays safe.',
  ),
  'damage': (
    'Damage and repairs',
    'Skip invulnerable ships and refresh only the health bars that changed.',
  ),
  'packed_vectors': (
    'Packed vectors',
    'Reverse a ship with a velocity change while a stationary beacon stays put.',
  ),
  'reusable_batch': (
    'Reusable projectiles',
    'Fire two shots and reuse the first one while the second keeps flying.',
  ),
};

Future<void> main(List<String> arguments) async {
  if (arguments.any((arg) => arg != '--offline')) {
    stderr.writeln('Usage: dart tool/build_pages.dart [--offline]');
    exitCode = 64;
    return;
  }
  Directory.current = Directory.fromUri(Platform.script.resolve('../'));
  final missing = Directory('example')
      .listSync()
      .whereType<File>()
      .map((file) => file.uri.pathSegments.last)
      .where((name) => name.endsWith('.dart'))
      .where(
          (name) => !examples.containsKey(name.substring(0, name.length - 5)));
  if (missing.isNotEmpty) {
    throw StateError(
        'Register the new examples in the gallery and runner: ${missing.join(', ')}');
  }
  for (final name in ['asteroids', 'benchmark']) {
    final app = '${name}_app';
    await run(app, 'flutter', ['pub', 'get', ...arguments]);
    await run(app, 'flutter', [
      'build',
      'web',
      '--release',
      '--wasm',
      '--no-pub',
      '--no-web-resources-cdn',
      '--base-href',
      '/dentity/$name/',
    ]);
    requireWasm('$app/build/web/main.dart.wasm');
  }
  await buildExamples(arguments);
  publishFiles();
  stdout.writeln('Serve build/pages/ and visit /dentity/');
}

Future<void> run(String directory, String tool, List<String> args) async {
  stdout.writeln('[$directory] $tool ${args.join(' ')}');
  final process = await Process.start(tool, args,
      workingDirectory: directory,
      mode: ProcessStartMode.inheritStdio,
      runInShell: Platform.isWindows);
  final status = await process.exitCode;
  if (status != 0) exit(status);
}

void requireWasm(String path) {
  final file = File(path).openSync();
  try {
    if (file.lengthSync() <= 8 ||
        String.fromCharCodes(file.readSync(4)) != '\x00asm') {
      throw StateError('Invalid WebAssembly module: $path');
    }
  } finally {
    file.closeSync();
  }
}

Future<void> buildExamples(List<String> arguments) async {
  // Keep browser and compiler dependencies out of the published ECS package.
  Directory('$runner/web').createSync(recursive: true);
  File('$templates/pubspec.yaml.in').copySync('$runner/pubspec.yaml');
  File('$templates/build.yaml').copySync('$runner/build.yaml');
  File('$templates/runner.dart.in').copySync('$runner/web/main.dart');
  for (final name in examples.keys) {
    File('example/$name.dart').copySync('$runner/web/$name.dart');
  }
  final dart = Platform.resolvedExecutable;
  await run(runner, dart, ['pub', 'get', ...arguments]);
  await run(runner, dart, ['analyze', 'web']);
  await run(runner, dart, [
    'run',
    'build_runner',
    'build',
    '--release',
    '--output',
    'web:dist',
    '--build-filter',
    'web/main.dart.*',
  ]);
  requireWasm('$runner/dist/main.wasm');
}

void publishFiles() {
  final output = Directory(site);
  if (output.existsSync()) output.deleteSync(recursive: true);
  Directory('$site/images').createSync(recursive: true);
  for (final name in ['asteroids', 'benchmark']) {
    final web = '${name}_app/build/web';
    for (final file
        in Directory(web).listSync(recursive: true).whereType<File>()) {
      final destination = '$site/$name${file.path.substring(web.length)}';
      File(destination).parent.createSync(recursive: true);
      file.copySync(destination);
    }
    File('docs/images/$name.png').copySync('$site/images/$name.png');
  }

  Directory('$site/examples').createSync();
  for (final file in Directory('$runner/dist').listSync().whereType<File>()) {
    final name = file.uri.pathSegments.last;
    if (name.startsWith('main.') && !name.endsWith('.map')) {
      file.copySync('$site/examples/$name');
    }
  }
  for (final name in ['style.css', 'logo.svg']) {
    File('$templates/$name').copySync('$site/$name');
  }
  writeGallery();
}

void writeGallery() {
  final cards = StringBuffer();
  final menu = StringBuffer();
  final sources = StringBuffer();
  examples.forEach((name, example) {
    final (title, summary) = example;
    cards.writeln('''
      <a class="example" href="examples/?example=$name">
        <strong>$title</strong><span>$summary</span>
      </a>''');
    menu.writeln('<a id="link-$name" href="?example=$name">$title</a>');
    final source = File('$runner/web/$name.dart').readAsStringSync();
    sources.writeln('''
      <section hidden id="$name">
        <h1>$title</h1>
        <p>$summary</p>
        <div class="bar">
          <h2>$name.dart</h2>
          <a href="https://github.com/LeeMatthewHiggins/dentity/blob/main/example/$name.dart">Source on GitHub ↗</a>
        </div>
        <pre tabindex="0"><code>${htmlEscape.convert(source)}</code></pre>
      </section>''');
  });
  File('$site/index.html').writeAsStringSync(File('$templates/index.html')
      .readAsStringSync()
      .replaceFirst('{{examples}}', cards.toString()));
  File('$site/examples/index.html').writeAsStringSync(
      File('$templates/examples.html')
          .readAsStringSync()
          .replaceFirst('{{menu}}', menu.toString())
          .replaceFirst('{{sources}}', sources.toString()));
}
