import 'dart:convert';

import 'package:dentity/dentity.dart';
import 'package:test/test.dart';

import 'test_helpers.dart';

class Target extends Component {
  final Entity id;
  Target(this.id);

  @override
  Target clone() => Target(id);

  @override
  int compareTo(other) => id.compareTo((other as Target).id);
}

class SaveTarget extends ComponentSerializer<Target> {
  final WorldSaveKeys keys;
  SaveTarget(this.keys);

  @override
  bool canSerialize(Object component) => component is Target;

  @override
  Map<String, Object> serialize(Target component) =>
      {'_type': 'target', 'to': keys.keyFor(component.id)};

  @override
  bool canDeserialize(Object data) =>
      data is Map && data['_type'] == 'target' && data['to'] is String;

  @override
  Target deserialize(Object data) =>
      Target(keys.entityFor((data as Map)['to'] as String));
}

class _InvalidPosition extends PositionJsonSerializer {
  @override
  Position deserialize(Object data) => throw const FormatException('Bad x');
}

final _saves = VersionedWorldCodec(
    serializers: (keys) => {
          Position: PositionJsonSerializer(),
          Target: SaveTarget(keys),
        });

World _fresh() => World.create(components: [Position, Velocity, Target]);

World _fixed() {
  final storage = ComponentManager(
    componentArrayFactories: {
      Target: () =>
          ContiguousSparseList<Target>(preallocateSize: 1, growStep: 0),
    },
    archetypeManagerFactory: ArchetypeManagerBigInt.new,
  );
  return World(storage, EntityManager(storage), []);
}

Map<String, Object> _link(String key, Object to) => {
      'key': key,
      'components': {
        'target': {'_type': 'target', 'to': to}
      }
    };

Map<String, Object> _save(List<Object?> entities) =>
    {'version': VersionedWorldCodec.currentVersion, 'entities': entities};

void main() {
  test('a cycle round trips through JSON into slots recycled in reverse order',
      () {
    final source = _fresh();
    final a = source.createEntity([Velocity(2, 3)]);
    final b = source.createEntity([Target(a)]);
    source.addComponents(a, [Target(b)]);
    source.flushEntityQueues();
    final save = _saves.serialize(source, keyFor: (id) => id == a ? 'a' : 'b');
    final records = save['entities'] as List;
    expect(records, [_link('a', 'b'), _link('b', 'a')]);

    World recycled() {
      final stage = _fresh();
      final first = stage.createEntity([]);
      final second = stage.createEntity([]);
      stage.flushEntityQueues();
      stage.destroyEntity(second);
      stage.destroyEntity(first);
      stage.flushEntityQueues();
      return stage;
    }

    final restored =
        _saves.restore(jsonDecode(jsonEncode(save)), createWorld: recycled);
    final keys = restored.keys;
    final world = restored.world;
    expect(keys.byKey, {'a': b, 'b': a});
    expect(keys.byKey.clear, throwsUnsupportedError);
    expect(world.getComponent<Target>(keys.entityFor('a'))!.id,
        keys.entityFor('b'));
    expect(world.getComponent<Target>(keys.entityFor('b'))!.id,
        keys.entityFor('a'));
    expect(world.getComponent<Velocity>(keys.entityFor('a')), isNull);
    expect(world.frameCount, 0);
    expect(world.hasPendingChanges, isFalse);
    expect(_saves.serialize(world, keyFor: keys.keyFor), save);
  });

  test('empty and transient-only entities retain keys and can be targets', () {
    final source = _fresh();
    final target = source.createEntity([Velocity(1, 2)]);
    source.createEntity([Target(target)]);
    source.flushEntityQueues();
    source.createEntity([Position(1, 2)]);
    final save =
        _saves.serialize(source, keyFor: (id) => id == target ? 't' : 'a');
    expect(source.hasPendingChanges, isTrue);
    final restored = _saves.restore(save, createWorld: _fresh);
    final t = restored.keys.entityFor('t');
    expect(restored.world.entityManager.entityCount, 2);
    expect(restored.world.entityManager.hasEntity(t), isTrue);
    expect(restored.world.getComponent<Velocity>(t), isNull);
    expect(
        restored.world.getComponent<Target>(restored.keys.entityFor('a'))!.id,
        t);
    expect(_saves.restore(_save([]), createWorld: _fresh).keys.byKey, isEmpty);
  });

  test('save rejects blank and duplicate keys and links outside the snapshot',
      () {
    final source = _fresh();
    final a = source.createEntity([]);
    source.createEntity([Target(a)]);
    source.flushEntityQueues();
    for (final key in [' ', 'same']) {
      expect(() => _saves.serialize(source, keyFor: (_) => key),
          throwsArgumentError);
    }
    source.destroyEntity(a);
    source.flushEntityQueues();
    expect(() => _saves.serialize(source, keyFor: (_) => 'b'),
        throwsArgumentError);
  });

  test('bad envelopes, duplicate keys and explicit unknown versions fail early',
      () {
    for (final bad in <Object?>[
      null,
      {'version': 2, 'entities': []},
      {'version': null, 'entities': []},
      {'version': '1', 'entities': []},
      {'version': 1, 'entities': {}},
      _save([null]),
      _save([
        {'components': {}}
      ]),
      _save([_link(' ', 'a')]),
      _save([_link('a', 'a'), _link('a', 'b')]),
    ]) {
      expect(
          () => _saves.restore(
                bad,
                createWorld: () => fail('Should validate before allocating'),
                legacyKeyFor: (_) => fail('Only unversioned data may migrate'),
              ),
          throwsArgumentError,
          reason: '$bad');
    }
  });

  test(
      'a running world and both queues survive decode, remap and capacity failures',
      () {
    final running = _fresh();
    final live = running.createEntity([Position(4, 5)]);
    running.flushEntityQueues();
    running.destroyEntity(live);
    final pending = running.createEntity([Velocity(7, 8)]);
    final valid = _link('a', 'b');
    final broken = _link('b', 'missing');
    final unknown = {
      'key': 'b',
      'components': {
        'x': {'_type': 'x'}
      }
    };
    for (final invalid in [unknown, _link('b', 42), broken]) {
      expect(() => _saves.restore(_save([valid, invalid]), createWorld: _fresh),
          throwsArgumentError);
    }
    expect(
        () => _saves.restore(_save([valid, _link('b', 'a')]),
            createWorld: _fixed),
        throwsStateError);
    expect(() => _saves.restore(_save([]), createWorld: () => running),
        throwsStateError);
    expect(running.entityManager.entities, [live]);
    expect(running.getComponent<Position>(live), Position(4, 5));
    expect(running.getComponent<Velocity>(pending), isNull);
    running.flushEntityQueues();
    expect(running.entityManager.entities, [pending]);
    expect(running.getComponent<Velocity>(pending), Velocity(7, 8));
  });

  test('an empty world with queued spawns cannot be used as a staging world',
      () {
    final running = _fresh();
    final pending = running.createEntity([]);
    expect(
        () => _saves.restore(_save([_link('a', 'a')]),
            createWorld: () => running),
        throwsStateError);
    expect(running.entityManager.entityCount, 0);
    running.flushEntityQueues();
    expect(running.entityManager.entities, [pending]);
  });

  test('failed decoders and missing stores never publish staged components',
      () {
    final source = _fresh();
    source.createEntity([Position(1, 2)]);
    source.flushEntityQueues();
    final data = _saves.serialize(source, keyFor: (_) => 'pilot');
    final badCodec =
        VersionedWorldCodec(serializers: (_) => {Position: _InvalidPosition()});
    final failed = _fresh();
    expect(() => badCodec.restore(data, createWorld: () => failed),
        throwsFormatException);
    expect(failed.entityManager.entityCount, 0);
    final noPosition = _fixed();
    expect(() => _saves.restore(data, createWorld: () => noPosition),
        throwsArgumentError);
    expect(noPosition.entityManager.entityCount, 0);
    expect(source.entityManager.entityCount, 1);
  });

  test('migration is explicit and can re-save an unversioned snapshot', () {
    final source = _fresh();
    source.createEntity([Position(3, 4)]);
    source.flushEntityQueues();
    final legacy = WorldSerialiserJson(
        source,
        EntitySerialiserJson(
            source.entityManager, {Position: PositionJsonSerializer()}));
    final old = legacy.serialize();
    expect(() => _saves.restore(old, createWorld: _fresh), throwsArgumentError);
    var next = 0;
    final migrated = _saves.restore(old,
        createWorld: _fresh, legacyKeyFor: (_) => 'import-${next++}');
    final upgraded =
        _saves.serialize(migrated.world, keyFor: migrated.keys.keyFor);
    final loaded = _saves.restore(upgraded, createWorld: _fresh);
    expect(
        loaded.world.getComponent<Position>(loaded.keys.entityFor('import-0')),
        Position(3, 4));
    expect(legacy.deserialize(old), hasLength(1));
    source.flushEntityQueues();
    expect(source.entityManager.entityCount, 2);
  });

  test('malformed legacy records and duplicate migration keys are rejected',
      () {
    for (final records in [
      [null],
      [
        {'components': 42}
      ],
      [
        {
          'components': {
            'invalid': {'_type': 'other'}
          }
        }
      ],
      [
        {'components': {}},
        {'components': {}}
      ],
    ]) {
      expect(
          () => _saves.restore({'entities': records},
              createWorld: _fresh, legacyKeyFor: (_) => 'same'),
          throwsArgumentError);
    }
  });
}
