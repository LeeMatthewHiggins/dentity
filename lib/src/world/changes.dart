part of 'world.dart';

/// One consumer's pending changes for a single component type.
///
/// Use [ChangesOnWorld.trackChanges] to subscribe. Keep one collection per
/// consumer and [dispose] it when done. No history is shared between readers.
final class ComponentChanges<T extends Component> {
  ComponentChanges._(this._listener);

  _ChangeListener? _listener;

  /// Take the touched lifetimes in first-change order and start a fresh set.
  ///
  /// Each lifetime appears once, even after several edits. Read the latest
  /// value with `ref.read<T>(world)`. A null value means the component or
  /// entity is gone. Reusing the same slot produces a different [EntityRef].
  /// Writes made while consuming these references go into the next drain.
  /// This never flushes pending commands.
  Iterable<EntityRef> drain() {
    final listener = _listener;
    if (listener == null) throw StateError('Change tracker is disposed');
    listener.manager._checkHealthy();
    final pending = listener.pending;
    if (pending.isEmpty) return const <EntityRef>[];
    listener.pending = {};
    return pending;
  }

  /// Stop recording, discard pending references and release the world.
  /// Calling this more than once is safe, even after a failed step.
  void dispose() {
    final listener = _listener;
    if (listener == null) return;
    listener.manager._componentManager._observers.remove(listener);
    _listener = null;
  }
}

/// Observe committed changes without running callbacks during storage writes.
extension ChangesOnWorld on World {
  /// Track additions, replacements, removals and explicitly marked writes.
  ///
  /// By default only future changes are recorded. Set [includeExisting] to
  /// seed the first drain from committed storage. Use [patch] or [markChanged]
  /// for in-place edits. [PackedQuery2.addScaled] marks its targets directly.
  /// Custom component managers must forward their component notifications
  /// to the superclass. Dispose the tracker when the consumer goes away.
  ///
  /// ```dart
  /// final changes = world.trackChanges<Position>(includeExisting: true);
  /// // After each simulation step, refresh only the affected sprites.
  /// for (final ref in changes.drain()) {
  ///   final position = ref.read<Position>(world);
  ///   if (position == null) {
  ///     sprites.remove(ref);
  ///   } else {
  ///     sprites[ref] = (position.x, position.y);
  ///   }
  /// }
  /// changes.dispose();
  /// ```
  ComponentChanges<T> trackChanges<T extends Component>(
      {bool includeExisting = false}) {
    _entityManager._checkHealthy();
    final store = column<T>();
    final listener = _ChangeListener(_entityManager, T);
    if (includeExisting) {
      for (final id in store.ids) {
        listener.pending.add(ref(id));
      }
    }
    _componentManager._observers.add(listener);
    return ComponentChanges<T>._(listener);
  }

  /// Signal an in-place field edit on an existing, committed component.
  /// Raw Dart field writes cannot be detected automatically.
  void markChanged<T extends Component>(Entity entity) {
    _mark<T>(entity);
  }

  /// Mark a committed component and edit its fields synchronously.
  /// The mark survives a throwing [update] because some fields may have
  /// changed. Drain after the callback returns.
  void patch<T extends Component>(Entity entity, void Function(T) update) {
    update(_mark<T>(entity));
  }

  T _mark<T extends Component>(Entity entity) {
    _entityManager._checkHealthy();
    final component = getComponent<T>(entity);
    if (component == null) {
      throw ArgumentError.value(entity, 'entity', 'No committed $T');
    }
    _componentManager._signal(entity, T);
    return component;
  }
}

extension _ChangeSignals on ComponentManager {
  bool _tracks(Type type) {
    for (final listener in _observers) {
      if (listener is _ChangeListener && listener.type == type) return true;
    }
    return false;
  }

  void _signal(Entity entity, Type type) {
    for (final listener in _observers) {
      if (listener is _ChangeListener) listener.touch(entity, type);
    }
  }
}

// Capture identity before removal or recycling. The component itself may
// belong to another entity by the time the consumer drains its set.
final class _ChangeListener implements ComponentManagerListener {
  _ChangeListener(this.manager, this.type);
  final EntityManager manager;
  final Type type;
  Set<EntityRef> pending = {};

  void touch(Entity entity, Type changed) {
    if (changed == type) pending.add(manager._ref(entity));
  }

  @override
  void onComponentAdded(Entity entity, Component component) =>
      touch(entity, component.runtimeType);

  @override
  void onComponentWillRemove(Entity entity, Component component) =>
      touch(entity, component.runtimeType);

  @override
  void onComponentReplaced(
          Entity entity, Component oldComponent, Component newComponent) =>
      touch(entity, newComponent.runtimeType);
}
