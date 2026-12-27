import 'dart:io';

/// Generate the scratch app from two local Dentity trees. The baseline must be
/// renamed throughout because it imports its own public package internally.
void main(List<String> args) {
  if (args.length != 2) {
    throw ArgumentError('Usage: prepare.dart <baseline> <scratch Flutter app>');
  }
  final current = File.fromUri(Platform.script).parent.parent.parent;
  final baseline = Directory(args.first).absolute;
  final app = Directory(args.last).absolute;
  final spec = File('${app.path}/pubspec.yaml');
  if (!spec.readAsStringSync().startsWith('name: dentity_mixed_probe\n')) {
    throw ArgumentError('Generate the dentity_mixed_probe scratch app first');
  }
  final alias = Directory('${app.path}/pr10');
  final original = File('${baseline.path}/pubspec.yaml').readAsStringSync();
  if (!original.startsWith('name: dentity\n')) {
    throw ArgumentError('Expected a Dentity checkout as the baseline');
  }
  alias.createSync();
  File('${alias.path}/pubspec.yaml').writeAsStringSync(
    original.replaceFirst('name: dentity\n', 'name: dentity_pr10\n'),
  );
  for (final file in Directory('${baseline.path}/lib')
      .listSync(recursive: true)
      .whereType<File>()) {
    if (file.path.endsWith('.dart')) {
      _copy(file,
          File('${alias.path}${file.path.substring(baseline.path.length)}'),
          baseline: true);
    }
  }
  for (final name in ['runtime.dart', 'mixed.dart']) {
    final source = File('${current.path}/benchmark/$name');
    _copy(source, File('${app.path}/lib/pr10/$name'), baseline: true);
    _copy(source, File('${app.path}/lib/optimized/$name'));
  }
  File('${current.path}/benchmark/mobile/main.dart.in')
      .copySync('${app.path}/lib/main.dart');
  File('${current.path}/benchmark/mobile/MainActivity.kt.in').copySync(
    '${app.path}/android/app/src/main/kotlin/dev/megasprite/bench/dentity_mixed_probe/MainActivity.kt',
  );
  spec.writeAsStringSync('''
name: dentity_mixed_probe
publish_to: none
environment:
  sdk: ^3.12.2
dependencies:
  flutter:
    sdk: flutter
  dentity:
    path: ${current.path}
  dentity_pr10:
    path: pr10
dev_dependencies:
  flutter_lints: ^6.0.0
''');
}

void _copy(File input, File output, {bool baseline = false}) {
  output.parent.createSync(recursive: true);
  final source = input.readAsStringSync();
  output.writeAsStringSync(
    baseline
        ? source.replaceAll('package:dentity/', 'package:dentity_pr10/')
        : source,
  );
}
