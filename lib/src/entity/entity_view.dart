part of '../world/world.dart';

/// A live, cached query for required and optionally excluded component types.
class EntityView extends Iterable<Entity> {
  final EntityManager _entityManager;
  final Archetype archetype;

  EntityView(this._entityManager, this.archetype);

  EntityView._filtered(EntityView base, List<Archetype> rejected)
      : _entityManager = base._entityManager,
        archetype = base.archetype {
    final rows = _MatchingEntities(_entityManager, archetype, rejected);
    // A custom manager may narrow its own iterator, e.g. to visible objects.
    _source =
        base.runtimeType == EntityView && base._entities is _MatchingEntities
            ? rows
            : base.where((id) {
                final mask = _entityManager.getArchetype(id);
                return mask != null && rows.matches(mask);
              });
  }

  factory EntityView.fromTypes(
    EntityManager entityManager,
    Set<Type> componentTypes,
  ) {
    final archetype = entityManager.componentManager.archetypeManager
        .getArchetype(componentTypes);
    return EntityView(entityManager, archetype);
  }

  Iterable<Entity>? _source;
  Iterable<Entity> get _entities =>
      _source ??= _entityManager.getEntitiesMatching(archetype);

  // A subclass may implement a narrower iterator than its underlying view.
  Iterable<Entity> get _queryRows =>
      runtimeType == EntityView ? _entities : this;

  /// Legacy access to live storage. Do not mutate it directly.
  @Deprecated('Use getComponent or World.query2 instead')
  SparseList<Component>? getComponentArray(Type type) =>
      _entityManager.componentManager.getComponentArray(type);

  @Deprecated('Use componentManager.getComponentByType instead')
  Component? getComponentForType(Type type, Entity entity) =>
      _entityManager.componentManager.getComponentByType(type, entity);

  @pragma('vm:prefer-inline')
  T? getComponent<T extends Component>(Entity entity) =>
      _entityManager.componentManager.getComponent<T>(entity);

  @override
  Iterator<Entity> get iterator => _entities.iterator;

  @override
  int get length => _entities.length;

  @override
  bool contains(Object? element) {
    // A custom manager may apply a narrower filter than the archetype.
    if (element is! Entity || _entities is! _MatchingEntities) {
      return _entities.contains(element);
    }
    final current = _entityManager.getArchetype(element);
    return current != null && (_entities as _MatchingEntities).matches(current);
  }
}

extension EntityViewOnEntityManager on EntityManager {
  EntityView view(Archetype archetype) => getOrCreateView(archetype);

  EntityView viewForTypes(Set<Type> types) {
    final archetype = componentManager.archetypeManager.getArchetype(types);
    return getOrCreateView(archetype);
  }
}
