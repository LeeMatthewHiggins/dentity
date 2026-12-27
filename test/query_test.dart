import 'package:dentity/dentity.dart';
import 'package:test/test.dart';

import 'test_helpers.dart';

void main() {
  test('bound columns follow changes, recycling and capacity growth', () {
    final world =
        World.create(components: [Position, Velocity], initialCapacity: 1);
    final query = world.query2<Position, Velocity>();
    final ids = List.generate(600,
        (i) => world.createEntity([Position(0, 0), Velocity(i.toDouble(), 1)]));
    world.process();
    world.entityManager.clearViewCache();
    world.destroyEntity(ids.last);
    world.process();
    final replacement = world.createEntity([Position(100, 0), Velocity(-3, 1)]);
    world.removeComponents(ids.first, [Velocity]);
    world.process();
    var count = 0;
    query.forEach((id, p, v) {
      count++;
      p.x += v.x;
    });
    expect(count, 599);
    expect(query.entities.contains(ids.first), isFalse);
    expect(query.entities.contains(replacement), isTrue);
    expect(world.getComponent<Position>(replacement)!.x, 97);
    expect(world.getComponent<Position>(ids[450])!.x, 450);
    expect(() => world.query2<Velocity, OtherComponent>(), throwsArgumentError);
  });

  test('archetypes work across word boundaries and reject duplicates', () {
    final registry = ArchetypeManagerBigInt(componentListFactories.keys);
    final top = registry.getArchetype([OtherComponent65]);
    final both = registry.getArchetype([OtherComponent1, OtherComponent65]);
    expect(registry.isSubtype(both, top), isTrue);
    expect(registry.isSupertype(top, both), isTrue);
    expect(
        registry.getComponentTypes(both), [OtherComponent1, OtherComponent65]);
    expect(() => ArchetypeManagerBigInt([Position, Position]),
        throwsArgumentError);
  });
}
