// GENERATED CODE - DO NOT MODIFY BY HAND.
// Run dart tool/generate_queries.dart from the repository root.

part of 'world.dart';

/// Live queries preserve view order. Groups trade extra memory and unordered
/// traversal for dense component references. Both track membership changes.
/// Bind once per system. Pass autoFlush: false for committed membership only.
extension TypedQueriesOnWorld on World {
  /// Visit 2 dense columns in unspecified order. Rows are built lazily.
  /// Skip any entity with a type in [exclude].
  Group2<A, B> group2<A extends Component, B extends Component>(
      {Set<Type> exclude = const {}, bool autoFlush = true}) {
    final view = viewForTypes({A, B}, exclude: exclude, autoFlush: autoFlush);
    return Group2._(view, _componentManager.getComponentArray(A)!,
        _componentManager.getComponentArray(B)!);
  }

  /// Visit 3 required columns in view order.
  /// Skip any entity with a type in [exclude].
  Query3<A, B, C>
      query3<A extends Component, B extends Component, C extends Component>(
          {Set<Type> exclude = const {}, bool autoFlush = true}) {
    final view =
        viewForTypes({A, B, C}, exclude: exclude, autoFlush: autoFlush);
    return Query3._(
        view,
        _componentManager.getComponentArray(A)!,
        _componentManager.getComponentArray(B)!,
        _componentManager.getComponentArray(C)!);
  }

  /// Visit 3 dense columns in unspecified order. Rows are built lazily.
  /// Skip any entity with a type in [exclude].
  Group3<A, B, C>
      group3<A extends Component, B extends Component, C extends Component>(
          {Set<Type> exclude = const {}, bool autoFlush = true}) {
    final view =
        viewForTypes({A, B, C}, exclude: exclude, autoFlush: autoFlush);
    return Group3._(
        view,
        _componentManager.getComponentArray(A)!,
        _componentManager.getComponentArray(B)!,
        _componentManager.getComponentArray(C)!);
  }

  /// Visit 4 required columns in view order.
  /// Skip any entity with a type in [exclude].
  Query4<A, B, C, D> query4<A extends Component, B extends Component,
          C extends Component, D extends Component>(
      {Set<Type> exclude = const {}, bool autoFlush = true}) {
    final view =
        viewForTypes({A, B, C, D}, exclude: exclude, autoFlush: autoFlush);
    return Query4._(
        view,
        _componentManager.getComponentArray(A)!,
        _componentManager.getComponentArray(B)!,
        _componentManager.getComponentArray(C)!,
        _componentManager.getComponentArray(D)!);
  }

  /// Visit 4 dense columns in unspecified order. Rows are built lazily.
  /// Skip any entity with a type in [exclude].
  Group4<A, B, C, D> group4<A extends Component, B extends Component,
          C extends Component, D extends Component>(
      {Set<Type> exclude = const {}, bool autoFlush = true}) {
    final view =
        viewForTypes({A, B, C, D}, exclude: exclude, autoFlush: autoFlush);
    return Group4._(
        view,
        _componentManager.getComponentArray(A)!,
        _componentManager.getComponentArray(B)!,
        _componentManager.getComponentArray(C)!,
        _componentManager.getComponentArray(D)!);
  }

  /// Visit 5 required columns in view order.
  /// Skip any entity with a type in [exclude].
  Query5<A, B, C, D, E> query5<A extends Component, B extends Component,
          C extends Component, D extends Component, E extends Component>(
      {Set<Type> exclude = const {}, bool autoFlush = true}) {
    final view =
        viewForTypes({A, B, C, D, E}, exclude: exclude, autoFlush: autoFlush);
    return Query5._(
        view,
        _componentManager.getComponentArray(A)!,
        _componentManager.getComponentArray(B)!,
        _componentManager.getComponentArray(C)!,
        _componentManager.getComponentArray(D)!,
        _componentManager.getComponentArray(E)!);
  }

  /// Visit 5 dense columns in unspecified order. Rows are built lazily.
  /// Skip any entity with a type in [exclude].
  Group5<A, B, C, D, E> group5<A extends Component, B extends Component,
          C extends Component, D extends Component, E extends Component>(
      {Set<Type> exclude = const {}, bool autoFlush = true}) {
    final view =
        viewForTypes({A, B, C, D, E}, exclude: exclude, autoFlush: autoFlush);
    return Group5._(
        view,
        _componentManager.getComponentArray(A)!,
        _componentManager.getComponentArray(B)!,
        _componentManager.getComponentArray(C)!,
        _componentManager.getComponentArray(D)!,
        _componentManager.getComponentArray(E)!);
  }

  /// Visit 6 required columns in view order.
  /// Skip any entity with a type in [exclude].
  Query6<A, B, C, D, E, F> query6<
          A extends Component,
          B extends Component,
          C extends Component,
          D extends Component,
          E extends Component,
          F extends Component>(
      {Set<Type> exclude = const {}, bool autoFlush = true}) {
    final view = viewForTypes({A, B, C, D, E, F},
        exclude: exclude, autoFlush: autoFlush);
    return Query6._(
        view,
        _componentManager.getComponentArray(A)!,
        _componentManager.getComponentArray(B)!,
        _componentManager.getComponentArray(C)!,
        _componentManager.getComponentArray(D)!,
        _componentManager.getComponentArray(E)!,
        _componentManager.getComponentArray(F)!);
  }

  /// Visit 6 dense columns in unspecified order. Rows are built lazily.
  /// Skip any entity with a type in [exclude].
  Group6<A, B, C, D, E, F> group6<
          A extends Component,
          B extends Component,
          C extends Component,
          D extends Component,
          E extends Component,
          F extends Component>(
      {Set<Type> exclude = const {}, bool autoFlush = true}) {
    final view = viewForTypes({A, B, C, D, E, F},
        exclude: exclude, autoFlush: autoFlush);
    return Group6._(
        view,
        _componentManager.getComponentArray(A)!,
        _componentManager.getComponentArray(B)!,
        _componentManager.getComponentArray(C)!,
        _componentManager.getComponentArray(D)!,
        _componentManager.getComponentArray(E)!,
        _componentManager.getComponentArray(F)!);
  }
}

/// Live ordered access to 2 components. Bind with [EntityViewOnWorld.query2].
/// Use a system or [World.edit] for structural changes during iteration.
class Query2<A extends Component, B extends Component> {
  Query2._(this.entities, this._a, this._b);

  /// Matching IDs in view order.
  final EntityView entities;
  final SparseList<Component> _a;
  final SparseList<Component> _b;

  /// Visit the current component instances for each matching ID.
  @pragma('vm:prefer-inline')
  void forEach(void Function(Entity id, A a, B b) visit) {
    final a = _a;
    final b = _b;
    final ids = entities._queryRows;
    if (ids is _MatchingEntities) {
      if (a is ContiguousSparseList<A> && b is ContiguousSparseList<B>) {
        for (final bucket in ids._buckets) {
          for (final id in bucket) {
            visit(id, a[id]!, b[id]!);
          }
        }
        return;
      }
      for (final bucket in ids._buckets) {
        for (final id in bucket) {
          visit(id, a[id] as A, b[id] as B);
        }
      }
    } else {
      for (final id in ids) {
        visit(id, a[id] as A, b[id] as B);
      }
    }
  }
}

/// An opt-in dense index for 2 components. Shares aligned references
/// between groups. Removing a row may move the final row into its place.
/// See [GroupStorageOnWorld.releaseGroupStorage] to release cached rows.
final class Group2<A extends Component, B extends Component>
    extends Query2<A, B> {
  Group2._(super.entities, super.a, super.b) : super._();

  late final bool _cacheable = _canIndex<A>(_a) && _canIndex<B>(_b);

  /// Visit dense rows. Custom storage and managers retain their own behavior.
  @override
  @pragma('vm:prefer-inline')
  void forEach(void Function(Entity id, A a, B b) visit) {
    final matches = entities._queryRows;
    if (matches is! _MatchingEntities || !matches.canGroup || !_cacheable) {
      return super.forEach(visit);
    }
    for (final bucket in matches._buckets) {
      if (bucket.isEmpty) continue;
      final revision = bucket._revision;
      final rows = bucket._dense ??= _DenseRows(bucket.owner, bucket);
      final ids = rows.ids;
      final a = rows.bind<A>(_a);
      final b = rows.bind<B>(_b);
      for (var i = 0; i < ids.length; i++) {
        visit(ids[i], a[i], b[i]);
        if (revision != bucket._revision) {
          throw ConcurrentModificationError(bucket);
        }
      }
    }
  }
}

/// Live ordered access to 3 components. Bind with [TypedQueriesOnWorld.query3].
/// Use a system or [World.edit] for structural changes during iteration.
class Query3<A extends Component, B extends Component, C extends Component> {
  Query3._(this.entities, this._a, this._b, this._c);

  /// Matching IDs in view order.
  final EntityView entities;
  final SparseList<Component> _a;
  final SparseList<Component> _b;
  final SparseList<Component> _c;

  /// Visit the current component instances for each matching ID.
  @pragma('vm:prefer-inline')
  void forEach(void Function(Entity id, A a, B b, C c) visit) {
    final a = _a;
    final b = _b;
    final c = _c;
    final ids = entities._queryRows;
    if (ids is _MatchingEntities) {
      if (a is ContiguousSparseList<A> &&
          b is ContiguousSparseList<B> &&
          c is ContiguousSparseList<C>) {
        for (final bucket in ids._buckets) {
          for (final id in bucket) {
            visit(id, a[id]!, b[id]!, c[id]!);
          }
        }
        return;
      }
      for (final bucket in ids._buckets) {
        for (final id in bucket) {
          visit(id, a[id] as A, b[id] as B, c[id] as C);
        }
      }
    } else {
      for (final id in ids) {
        visit(id, a[id] as A, b[id] as B, c[id] as C);
      }
    }
  }
}

/// An opt-in dense index for 3 components. Shares aligned references
/// between groups. Removing a row may move the final row into its place.
/// See [GroupStorageOnWorld.releaseGroupStorage] to release cached rows.
final class Group3<A extends Component, B extends Component,
    C extends Component> extends Query3<A, B, C> {
  Group3._(super.entities, super.a, super.b, super.c) : super._();

  late final bool _cacheable =
      _canIndex<A>(_a) && _canIndex<B>(_b) && _canIndex<C>(_c);

  /// Visit dense rows. Custom storage and managers retain their own behavior.
  @override
  @pragma('vm:prefer-inline')
  void forEach(void Function(Entity id, A a, B b, C c) visit) {
    final matches = entities._queryRows;
    if (matches is! _MatchingEntities || !matches.canGroup || !_cacheable) {
      return super.forEach(visit);
    }
    for (final bucket in matches._buckets) {
      if (bucket.isEmpty) continue;
      final revision = bucket._revision;
      final rows = bucket._dense ??= _DenseRows(bucket.owner, bucket);
      final ids = rows.ids;
      final a = rows.bind<A>(_a);
      final b = rows.bind<B>(_b);
      final c = rows.bind<C>(_c);
      for (var i = 0; i < ids.length; i++) {
        visit(ids[i], a[i], b[i], c[i]);
        if (revision != bucket._revision) {
          throw ConcurrentModificationError(bucket);
        }
      }
    }
  }
}

/// Live ordered access to 4 components. Bind with [TypedQueriesOnWorld.query4].
/// Use a system or [World.edit] for structural changes during iteration.
class Query4<A extends Component, B extends Component, C extends Component,
    D extends Component> {
  Query4._(this.entities, this._a, this._b, this._c, this._d);

  /// Matching IDs in view order.
  final EntityView entities;
  final SparseList<Component> _a;
  final SparseList<Component> _b;
  final SparseList<Component> _c;
  final SparseList<Component> _d;

  /// Visit the current component instances for each matching ID.
  @pragma('vm:prefer-inline')
  void forEach(void Function(Entity id, A a, B b, C c, D d) visit) {
    final a = _a;
    final b = _b;
    final c = _c;
    final d = _d;
    final ids = entities._queryRows;
    if (ids is _MatchingEntities) {
      if (a is ContiguousSparseList<A> &&
          b is ContiguousSparseList<B> &&
          c is ContiguousSparseList<C> &&
          d is ContiguousSparseList<D>) {
        for (final bucket in ids._buckets) {
          for (final id in bucket) {
            visit(id, a[id]!, b[id]!, c[id]!, d[id]!);
          }
        }
        return;
      }
      for (final bucket in ids._buckets) {
        for (final id in bucket) {
          visit(id, a[id] as A, b[id] as B, c[id] as C, d[id] as D);
        }
      }
    } else {
      for (final id in ids) {
        visit(id, a[id] as A, b[id] as B, c[id] as C, d[id] as D);
      }
    }
  }
}

/// An opt-in dense index for 4 components. Shares aligned references
/// between groups. Removing a row may move the final row into its place.
/// See [GroupStorageOnWorld.releaseGroupStorage] to release cached rows.
final class Group4<A extends Component, B extends Component,
    C extends Component, D extends Component> extends Query4<A, B, C, D> {
  Group4._(super.entities, super.a, super.b, super.c, super.d) : super._();

  late final bool _cacheable = _canIndex<A>(_a) &&
      _canIndex<B>(_b) &&
      _canIndex<C>(_c) &&
      _canIndex<D>(_d);

  /// Visit dense rows. Custom storage and managers retain their own behavior.
  @override
  @pragma('vm:prefer-inline')
  void forEach(void Function(Entity id, A a, B b, C c, D d) visit) {
    final matches = entities._queryRows;
    if (matches is! _MatchingEntities || !matches.canGroup || !_cacheable) {
      return super.forEach(visit);
    }
    for (final bucket in matches._buckets) {
      if (bucket.isEmpty) continue;
      final revision = bucket._revision;
      final rows = bucket._dense ??= _DenseRows(bucket.owner, bucket);
      final ids = rows.ids;
      final a = rows.bind<A>(_a);
      final b = rows.bind<B>(_b);
      final c = rows.bind<C>(_c);
      final d = rows.bind<D>(_d);
      for (var i = 0; i < ids.length; i++) {
        visit(ids[i], a[i], b[i], c[i], d[i]);
        if (revision != bucket._revision) {
          throw ConcurrentModificationError(bucket);
        }
      }
    }
  }
}

/// Live ordered access to 5 components. Bind with [TypedQueriesOnWorld.query5].
/// Use a system or [World.edit] for structural changes during iteration.
class Query5<A extends Component, B extends Component, C extends Component,
    D extends Component, E extends Component> {
  Query5._(this.entities, this._a, this._b, this._c, this._d, this._e);

  /// Matching IDs in view order.
  final EntityView entities;
  final SparseList<Component> _a;
  final SparseList<Component> _b;
  final SparseList<Component> _c;
  final SparseList<Component> _d;
  final SparseList<Component> _e;

  /// Visit the current component instances for each matching ID.
  @pragma('vm:prefer-inline')
  void forEach(void Function(Entity id, A a, B b, C c, D d, E e) visit) {
    final a = _a;
    final b = _b;
    final c = _c;
    final d = _d;
    final e = _e;
    final ids = entities._queryRows;
    if (ids is _MatchingEntities) {
      if (a is ContiguousSparseList<A> &&
          b is ContiguousSparseList<B> &&
          c is ContiguousSparseList<C> &&
          d is ContiguousSparseList<D> &&
          e is ContiguousSparseList<E>) {
        for (final bucket in ids._buckets) {
          for (final id in bucket) {
            visit(id, a[id]!, b[id]!, c[id]!, d[id]!, e[id]!);
          }
        }
        return;
      }
      for (final bucket in ids._buckets) {
        for (final id in bucket) {
          visit(id, a[id] as A, b[id] as B, c[id] as C, d[id] as D, e[id] as E);
        }
      }
    } else {
      for (final id in ids) {
        visit(id, a[id] as A, b[id] as B, c[id] as C, d[id] as D, e[id] as E);
      }
    }
  }
}

/// An opt-in dense index for 5 components. Shares aligned references
/// between groups. Removing a row may move the final row into its place.
/// See [GroupStorageOnWorld.releaseGroupStorage] to release cached rows.
final class Group5<
    A extends Component,
    B extends Component,
    C extends Component,
    D extends Component,
    E extends Component> extends Query5<A, B, C, D, E> {
  Group5._(super.entities, super.a, super.b, super.c, super.d, super.e)
      : super._();

  late final bool _cacheable = _canIndex<A>(_a) &&
      _canIndex<B>(_b) &&
      _canIndex<C>(_c) &&
      _canIndex<D>(_d) &&
      _canIndex<E>(_e);

  /// Visit dense rows. Custom storage and managers retain their own behavior.
  @override
  @pragma('vm:prefer-inline')
  void forEach(void Function(Entity id, A a, B b, C c, D d, E e) visit) {
    final matches = entities._queryRows;
    if (matches is! _MatchingEntities || !matches.canGroup || !_cacheable) {
      return super.forEach(visit);
    }
    for (final bucket in matches._buckets) {
      if (bucket.isEmpty) continue;
      final revision = bucket._revision;
      final rows = bucket._dense ??= _DenseRows(bucket.owner, bucket);
      final ids = rows.ids;
      final a = rows.bind<A>(_a);
      final b = rows.bind<B>(_b);
      final c = rows.bind<C>(_c);
      final d = rows.bind<D>(_d);
      final e = rows.bind<E>(_e);
      for (var i = 0; i < ids.length; i++) {
        visit(ids[i], a[i], b[i], c[i], d[i], e[i]);
        if (revision != bucket._revision) {
          throw ConcurrentModificationError(bucket);
        }
      }
    }
  }
}

/// Live ordered access to 6 components. Bind with [TypedQueriesOnWorld.query6].
/// Use a system or [World.edit] for structural changes during iteration.
class Query6<A extends Component, B extends Component, C extends Component,
    D extends Component, E extends Component, F extends Component> {
  Query6._(this.entities, this._a, this._b, this._c, this._d, this._e, this._f);

  /// Matching IDs in view order.
  final EntityView entities;
  final SparseList<Component> _a;
  final SparseList<Component> _b;
  final SparseList<Component> _c;
  final SparseList<Component> _d;
  final SparseList<Component> _e;
  final SparseList<Component> _f;

  /// Visit the current component instances for each matching ID.
  @pragma('vm:prefer-inline')
  void forEach(void Function(Entity id, A a, B b, C c, D d, E e, F f) visit) {
    final a = _a;
    final b = _b;
    final c = _c;
    final d = _d;
    final e = _e;
    final f = _f;
    final ids = entities._queryRows;
    if (ids is _MatchingEntities) {
      if (a is ContiguousSparseList<A> &&
          b is ContiguousSparseList<B> &&
          c is ContiguousSparseList<C> &&
          d is ContiguousSparseList<D> &&
          e is ContiguousSparseList<E> &&
          f is ContiguousSparseList<F>) {
        for (final bucket in ids._buckets) {
          for (final id in bucket) {
            visit(id, a[id]!, b[id]!, c[id]!, d[id]!, e[id]!, f[id]!);
          }
        }
        return;
      }
      for (final bucket in ids._buckets) {
        for (final id in bucket) {
          visit(id, a[id] as A, b[id] as B, c[id] as C, d[id] as D, e[id] as E,
              f[id] as F);
        }
      }
    } else {
      for (final id in ids) {
        visit(id, a[id] as A, b[id] as B, c[id] as C, d[id] as D, e[id] as E,
            f[id] as F);
      }
    }
  }
}

/// An opt-in dense index for 6 components. Shares aligned references
/// between groups. Removing a row may move the final row into its place.
/// See [GroupStorageOnWorld.releaseGroupStorage] to release cached rows.
final class Group6<
    A extends Component,
    B extends Component,
    C extends Component,
    D extends Component,
    E extends Component,
    F extends Component> extends Query6<A, B, C, D, E, F> {
  Group6._(super.entities, super.a, super.b, super.c, super.d, super.e, super.f)
      : super._();

  late final bool _cacheable = _canIndex<A>(_a) &&
      _canIndex<B>(_b) &&
      _canIndex<C>(_c) &&
      _canIndex<D>(_d) &&
      _canIndex<E>(_e) &&
      _canIndex<F>(_f);

  /// Visit dense rows. Custom storage and managers retain their own behavior.
  @override
  @pragma('vm:prefer-inline')
  void forEach(void Function(Entity id, A a, B b, C c, D d, E e, F f) visit) {
    final matches = entities._queryRows;
    if (matches is! _MatchingEntities || !matches.canGroup || !_cacheable) {
      return super.forEach(visit);
    }
    for (final bucket in matches._buckets) {
      if (bucket.isEmpty) continue;
      final revision = bucket._revision;
      final rows = bucket._dense ??= _DenseRows(bucket.owner, bucket);
      final ids = rows.ids;
      final a = rows.bind<A>(_a);
      final b = rows.bind<B>(_b);
      final c = rows.bind<C>(_c);
      final d = rows.bind<D>(_d);
      final e = rows.bind<E>(_e);
      final f = rows.bind<F>(_f);
      for (var i = 0; i < ids.length; i++) {
        visit(ids[i], a[i], b[i], c[i], d[i], e[i], f[i]);
        if (revision != bucket._revision) {
          throw ConcurrentModificationError(bucket);
        }
      }
    }
  }
}
