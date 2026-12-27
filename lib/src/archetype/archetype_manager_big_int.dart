import 'archetype.dart';

/// A bit per registered type, including types beyond the machine word size.
class ArchetypeManagerBigInt implements ArchetypeManagerInterface {
  final Map<Type, int> _indices = {};
  final List<Type> _types;
  final List<BigInt> _bits = [];

  ArchetypeManagerBigInt(Iterable<Type> types)
      : _types = List.unmodifiable(types) {
    for (var i = 0; i < _types.length; i++) {
      final type = _types[i];
      if (_indices.containsKey(type)) {
        throw ArgumentError.value(type, 'types', 'Duplicate registration');
      }
      _indices[type] = i;
      _bits.add(BigInt.one << i);
    }
  }

  @override
  Archetype getArchetype(Iterable<Type> componentTypes) {
    var mask = BigInt.zero;
    for (final type in componentTypes) {
      final index = _indices[type];
      if (index == null) {
        throw ArgumentError.value(type, 'componentTypes', 'Unregistered type');
      }
      mask = identical(mask, BigInt.zero) ? _bits[index] : mask | _bits[index];
    }
    return mask;
  }

  @override
  Iterable<Type> getComponentTypes(Archetype archetype) {
    final mask = archetype as BigInt;
    return [
      for (var i = 0; i < _types.length; i++)
        if ((mask & _bits[i]) != BigInt.zero) _types[i]
    ];
  }

  @pragma('vm:prefer-inline')
  @override
  bool isSubtype(Archetype a, Archetype b) =>
      ((a as BigInt) & (b as BigInt)) == b;

  @pragma('vm:prefer-inline')
  @override
  bool isSupertype(Archetype a, Archetype b) => isSubtype(b, a);

  @override
  bool matches(Iterable<Type> componentTypes) =>
      componentTypes.every(_indices.containsKey);

  @pragma('vm:prefer-inline')
  @override
  int? getTypeIndex(Type type) => _indices[type];
}
