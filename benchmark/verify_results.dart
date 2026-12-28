/// Check the workload signature and require one consistent toolchain per
/// runtime across every row in a comparison.
void verifyResult(
  Map<String, dynamic> row,
  Map<String, Object> expected, {
  required String context,
  required bool peer,
  required Map<String, String> environment,
}) {
  for (final MapEntry(:key, :value) in expected.entries) {
    if (row[key] != value) {
      throw StateError('$context expected $key=$value, got ${row[key]}');
    }
  }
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
