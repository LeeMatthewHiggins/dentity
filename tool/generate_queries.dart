import 'dart:io';

/// Dart has no variadic generic type parameters. Keep one implementation for
/// the five arities and generate static calls without per-row lists or records.
void main() {
  final output = StringBuffer('''
// GENERATED CODE - DO NOT MODIFY BY HAND.
// Run dart tool/generate_queries.dart from the repository root.

part of 'world.dart';

/// Live queries preserve view order. Groups trade extra memory and unordered
/// traversal for dense component references. Both track membership changes.
/// Bind once per system. Pass autoFlush: false for committed membership only.
extension TypedQueriesOnWorld on World {
''');
  final classes = StringBuffer();
  for (var arity = 2; arity <= 6; arity++) {
    final types = 'ABCDEF'.split('').take(arity).toList();
    String join(String Function(String t, String key) render,
            [String separator = ', ']) =>
        types.map((t) => render(t, t.toLowerCase())).join(separator);
    final args = types.join(', ');
    final bounds = join((t, _) => '$t extends Component');
    final visit = 'void Function(Entity id, ${join((t, k) => '$t $k')}) visit';
    final stores = join((t, _) => '_componentManager.getComponentArray($t)!');
    final query = 'Query$arity';
    final group = 'Group$arity';
    for (final kind in [query, group]) {
      if (arity == 2 && kind == query) continue; // Existing extension.
      final method = kind.toLowerCase();
      final doc = kind == query
          ? 'Visit $arity required columns in view order.'
          : 'Visit $arity dense columns in unspecified order. Rows are built lazily.';
      output.writeln('''
      /// $doc
      /// Skip any entity with a type in [exclude].
      $kind<$args> $method<$bounds>(
        {Set<Type> exclude = const {}, bool autoFlush = true}) {
        final view = viewForTypes({$args}, exclude: exclude, autoFlush: autoFlush);
        return $kind._(view, $stores);
      }
      ''');
    }

    final typed = join((t, k) => '$k is ContiguousSparseList<$t>', ' && ');
    final fallback = join((t, k) => '$k[id] as $t');
    classes.writeln('''
    /// Live ordered access to $arity components. Bind with [${arity == 2 ? 'EntityViewOnWorld' : 'TypedQueriesOnWorld'}.query$arity].
    /// Use a system or [World.edit] for structural changes during iteration.
    class $query<$bounds> {
      $query._(this.entities, ${join((_, k) => 'this._$k')});

      /// Matching IDs in view order.
      final EntityView entities;
      ${join((_, k) => 'final SparseList<Component> _$k;', '\n')}

      /// Visit the current component instances for each matching ID.
      @pragma('vm:prefer-inline')
      void forEach($visit) {
        ${join((_, k) => 'final $k = _$k;', '\n')}
        final ids = entities._queryRows;
        if (ids is _MatchingEntities) {
          if ($typed) {
            for (final bucket in ids._buckets) {
              for (final id in bucket) {
                visit(id, ${join((_, k) => '$k[id]!')});
              }
            }
            return;
          }
          for (final bucket in ids._buckets) {
            for (final id in bucket) {
              visit(id, $fallback);
            }
          }
        } else {
          for (final id in ids) {
            visit(id, $fallback);
          }
        }
      }
    }

    /// An opt-in dense index for $arity components. Shares aligned references
    /// between groups. Removing a row may move the final row into its place.
    /// See [GroupStorageOnWorld.releaseGroupStorage] to release cached rows.
    final class $group<$bounds> extends $query<$args> {
      $group._(super.entities, ${join((_, k) => 'super.$k')}) : super._();

      late final bool _cacheable = ${join((t, k) => '_canIndex<$t>(_$k)', ' && ')};

      /// Visit dense rows. Custom storage and managers retain their own behavior.
      @override
      @pragma('vm:prefer-inline')
      void forEach($visit) {
        final matches = entities._queryRows;
        if (matches is! _MatchingEntities || !matches.canGroup || !_cacheable) {
          return super.forEach(visit);
        }
        for (final bucket in matches._buckets) {
          if (bucket.isEmpty) continue;
          final revision = bucket._revision;
          final rows = bucket._dense ??= _DenseRows(bucket.owner, bucket);
          final ids = rows.ids;
          ${join((t, k) => 'final $k = rows.bind<$t>(_$k);', '\n')}
          for (var i = 0; i < ids.length; i++) {
            visit(ids[i], ${join((_, k) => '$k[i]')});
            if (revision != bucket._revision) { throw ConcurrentModificationError(bucket); }
          }
        }
      }
    }
    ''');
  }
  output.writeln('}');
  output.write(classes);
  const path = 'lib/src/world/queries.g.dart';
  File(path).writeAsStringSync(output.toString());
  final result = Process.runSync(Platform.resolvedExecutable, ['format', path]);
  if (result.exitCode != 0) throw StateError(result.stderr.toString());
}
