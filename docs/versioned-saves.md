# Versioned world saves

Use `VersionedWorldCodec` to replace a simulation after restoring linked
entities. Keep `WorldSerialiserJson` for unversioned data you want to append
to an existing world. Version 2.0 validates all component records before
it starts allocating IDs. See the [migration notes](../README.md#migration-guides)
for decoder requirements.

## Save a cycle

Give each entity a permanent application key when the game creates it.
Keys such as `pilot` and `escort` survive slot reuse. An integer `Entity` is
only valid for the lifetime of that entity within its world.

This example saves two entities targeting each other. The component
serializer explicitly translates the target to a string. Use the same
lookup for every reference, including IDs nested inside lists or maps.

```dart
import 'dart:convert';
import 'package:dentity/dentity.dart';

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

World newWorld() => World.create(components: [Target]);

final saves = VersionedWorldCodec(
  serializers: (keys) => {Target: SaveTarget(keys)},
);

void main() {
  var running = newWorld();
  final pilot = running.createEntity([]);
  final escort = running.createEntity([Target(pilot)]);
  running.addComponents(pilot, [Target(escort)]);
  running.flushEntityQueues();
  final names = {pilot: 'pilot', escort: 'escort'};
  final text = jsonEncode(saves.serialize(running, keyFor: (id) => names[id]!));

  // Until restore succeeds the original world and its queues remain in use.
  final loaded = saves.restore(jsonDecode(text), createWorld: newWorld);
  running = loaded.world;
  final pilotNow = loaded.keys.entityFor('pilot');
  final target = running.getComponent<Target>(pilotNow)!;
  assert(target.id == loaded.keys.entityFor('escort'));
}
```

The version 1 envelope stores one key per entity and preserves the existing
JSON component format.

```json
{
  "version": 1,
  "entities": [
    {"key": "pilot", "components": {"target": {"_type": "target", "to": "escort"}}},
    {"key": "escort", "components": {"target": {"_type": "target", "to": "pilot"}}}
  ]
}
```

## Restore safely

1. Save between ticks. Serialization reads committed entities and leaves
   pending queues alone. Flush first to include queued changes. Make each
   key a unique, nonblank, case-sensitive string.
2. Supply a factory that creates a dedicated, empty world with fresh
   component storage, systems and listeners. Idle empty worlds with recycled
   slots are valid. Worlds with live entities, pending work, an active update
   or a failed tick are rejected. Give fixed columns enough capacity for
   the assigned slots.
3. Restore reserves every destination ID before decoding components.
   `WorldSaveKeys.entityFor` can resolve later records and cycles. Missing
   keys, duplicate keys, unknown component tags and unresolved references
   fail the load. Optional links should explicitly encode absence as null.
4. Successful restore returns a fully flushed world without running a
   simulation tick. Only then swap worlds, rebuild cached queries and restore
   any application state. Use `loaded.keys.byKey` to rebuild the game's
   identity index. This read-only mapping is a snapshot. Update your own
   index when entities spawn or die.

If a factory, decoder, reference lookup, allocation or flush throws, discard
the staging world. Keep the previous world active. Do not share mutable
components or columns with the old world. Keep callbacks free of external
side effects since a failed load cannot undo them.

As with the append codec, a missing serializer or a null serialization
result omits that component. An entity with no saved components still has
a key and can be referenced. Recreate transient components after restoration.
System state, clocks, random seeds and pending commands are outside this
format. The envelope version is independent of your own component schemas.

## Migrate unversioned data once

An unversioned `WorldSerialiserJson` snapshot has no entity keys. The
following importer assigns a new key to each record in an old save with
**no inter-entity links**. Pass a codec configured with serializers for the
old component tags and a factory registering those component types.

```dart
String upgradeSave(
  String oldText,
  VersionedWorldCodec codec,
  World Function() createWorld,
) {
  var next = 0;
  final migrated = codec.restore(
    jsonDecode(oldText),
    createWorld: createWorld,
    legacyKeyFor: (_) => 'import-${next++}',
  );
  return jsonEncode(codec.serialize(
    migrated.world,
    keyFor: migrated.keys.keyFor,
  ));
}
```

Persist the upgraded save and keep the original until the new one loads.
If old data already contains a stable name, recover it from each record's
`components` map in `legacyKeyFor`. If it contains raw target IDs, convert
them using the original ID-to-key index before decoding. Record order
cannot recover recycled IDs. Reject or explicitly repair links if that
index is gone.

Missing versions require an explicit `legacyKeyFor`. An explicit unsupported
version, including null, always fails. Migrate those envelopes separately.
Malformed legacy components and duplicate migration keys fail the same
checks as versioned input.

The [regression suite](../test/versioned_world_codec_test.dart) exercises
cycles, reversed slot reuse, migration, malformed snapshots and failures
during staging.
