import 'dart:convert';

import 'package:dentity/dentity.dart';
import 'package:test/test.dart';

import 'test_helpers.dart';

World _world() {
  final components = ComponentManager(
    componentArrayFactories: {
      Position: SimpleSparseList<Position>.new,
      Velocity: SimpleSparseList<Velocity>.new,
    },
    archetypeManagerFactory: ArchetypeManagerBigInt.new,
  );
  return World(components, EntityManager(components), []);
}

EntitySerialiserJson _codec(World world) =>
    EntitySerialiserJson(world.entityManager, {
      Position: PositionJsonSerializer(),
      Velocity: VelocityJsonSerializer(),
      OtherComponent: OtherComponentJsonSerializer(),
    });

Map<String, Object> _position(double x) =>
    {'_type': 'Position', 'x': x, 'y': 42.0};

class _CatchAllVelocity extends VelocityJsonSerializer {
  @override
  bool canDeserialize(Object data) => true;

  @override
  Velocity deserialize(Object data) =>
      throw StateError('Ambiguous input must be rejected before decoding');
}

class _TransientPosition extends PositionJsonSerializer {
  @override
  ComponentRepresentation? serialize(Position component) => null;
}

void main() {
  test('an empty world and an entity with no components round trip', () {
    final world = _world();
    final codec = WorldSerialiserJson(world, _codec(world));
    expect(codec.deserialize(codec.serialize()), isEmpty);
    world.createEntity([]);
    world.flushEntityQueues();
    final restored =
        codec.deserialize(jsonDecode(jsonEncode(codec.serialize())));
    world.flushEntityQueues();
    expect(world.entityManager.entities, hasLength(2));
    expect(world.entityManager.componentManager.getComponents(restored.single),
        isEmpty);
  });

  test('loading appends new IDs and captures the data at decode time', () {
    final world = _world();
    final id = world.createEntity([Position(1, 2), Velocity(3, 4)]);
    world.flushEntityQueues();
    final codec = WorldSerialiserJson(world, _codec(world));
    final json = jsonDecode(jsonEncode(codec.serialize())) as Map;
    final loaded = codec.deserialize(json).single;
    expect(loaded, isNot(id));
    json['entities'].single['components']['Position']['x'] = 7.0;
    world.flushEntityQueues();
    expect(world.getComponent<Position>(loaded), Position(1, 2));
    expect(world.getComponent<Velocity>(loaded), Velocity(3, 4));
    expect(world.getComponent<Position>(loaded),
        isNot(same(world.getComponent<Position>(id))));
  });

  test('a codec cannot accidentally write to a different world', () {
    expect(() => WorldSerialiserJson(_world(), _codec(_world())),
        throwsArgumentError);
  });

  test('a missing or pending ID cannot be saved as an empty entity', () {
    final world = _world();
    final codec = _codec(world);
    final id = world.createEntity([Position(7, 8)]);
    expect(() => codec.serializeEntity(id), throwsStateError);
    world.flushEntityQueues();
    world.destroyEntity(id);
    world.flushEntityQueues();
    expect(() => codec.serializeEntity(id), throwsStateError);
  });

  test('a duplicate tag cannot silently overwrite an earlier component', () {
    final codec = _codec(_world());
    expect(
        () => codec.serializeEntityComponents(1, [_position(2), _position(3)]),
        throwsArgumentError);
  });

  test('serializer registration is a snapshot for both reads and writes', () {
    final registrations = <Type, ComponentSerializer>{
      Position: PositionJsonSerializer(),
    };
    final codec = EntityComponentsSerializer(registrations);
    registrations.clear();
    expect(codec.serializeComponent(Position(2, 42)), _position(2));
    expect(codec.deserializeComponent(_position(2)), Position(2, 42));
  });

  test('ambiguous input is rejected before decoding in either order', () {
    for (final registrations in <Map<Type, ComponentSerializer>>[
      {Position: PositionJsonSerializer(), Velocity: _CatchAllVelocity()},
      {Velocity: _CatchAllVelocity(), Position: PositionJsonSerializer()},
    ]) {
      final codec = EntityComponentsSerializer(registrations);
      expect(
          () => codec.deserializeComponent(_position(3)), throwsArgumentError);
    }
  });

  test('decoded type must match the codec key even if registered in the world',
      () {
    final world = _world();
    final codec = EntitySerialiserJson(world.entityManager, {
      Velocity: PositionJsonSerializer(),
    });
    expect(
        () => codec.deserializeEntity({
              'components': {'Position': _position(3)}
            }),
        throwsArgumentError);
    world.flushEntityQueues();
    expect(world.entityManager.entities, isEmpty);
  });

  test('a serializer returning null still marks its component transient', () {
    final codec = EntityComponentsSerializer({Position: _TransientPosition()});
    expect(codec.serializeComponents([Position(1, 2)]), isEmpty);
  });

  test('absent serializers are transient but a mismatched one is rejected', () {
    final world = _world();
    final id = world.createEntity([Position(2, 4), Velocity(5, 7)]);
    world.flushEntityQueues();
    final codec = EntitySerialiserJson(world.entityManager, {
      Position: PositionJsonSerializer(),
    });
    final copy = codec.deserializeEntity(codec.serializeEntity(id));
    world.flushEntityQueues();
    expect(world.getComponent<Position>(copy), Position(2, 4));
    expect(world.getComponent<Velocity>(copy), isNull);
    final bad = EntitySerialiserJson(world.entityManager, {
      Position: VelocityJsonSerializer(),
    });
    expect(() => bad.serializeEntity(id), throwsArgumentError);
  });

  test('a malformed entry cannot partially load earlier valid entities', () {
    for (final invalid in <Object?>[
      null,
      42,
      {
        'components': {'Position': null}
      },
      {
        'components': {'Wrong': _position(2)}
      },
      {
        'components': {
          'Bad': {'_type': 'Bad'}
        }
      },
      {
        'components': {
          'OtherComponent': {'_type': 'OtherComponent'}
        }
      },
    ]) {
      final world = _world();
      final codec = WorldSerialiserJson(world, _codec(world));
      final pending = world.createEntity([Velocity(1, 2)]);
      expect(
        () => codec.deserialize({
          'entities': [
            {
              'components': {'Position': _position(2)}
            },
            invalid,
          ],
        }),
        throwsArgumentError,
      );
      world.flushEntityQueues();
      expect(world.entityManager.entities, [pending], reason: '$invalid');
    }
  });
}
