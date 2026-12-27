import 'dart:math';

import 'package:dentity/dentity.dart';
import 'package:test/test.dart';

void main() {
  for (final store in <String, SparseList<int?> Function()>{
    'simple': SimpleSparseList<int?>.new,
    'contiguous': () =>
        ContiguousSparseList<int?>(preallocateSize: 0, growStep: 1),
  }.entries) {
    group(store.key, () {
      test('negative IDs are absent and cannot be allocated', () {
        final list = store.value();
        expect(list[-1], isNull);
        list.remove(-1);
        expect(() => list[-1] = 5, throwsRangeError);
        expect(list, isEmpty);
      });

      test('indexed storage matches insertion order through growth and reuse',
          () {
        final list = store.value();
        final expected = <int, int?>{};
        final random = Random(41);
        for (var i = 0; i < 2000; i++) {
          final index = random.nextInt(300);
          if (i % 500 == 0) {
            list.clear();
            expected.clear();
          } else if (i % 4 == 0) {
            list.remove(index);
            expected.remove(index);
          } else {
            final value = i % 7 == 0 ? null : i;
            list[index] = value;
            expected[index] = value;
          }
          expect(list.length, expected.length);
          expect(list[index], expected[index]);
          if (i % 67 == 0) {
            expect(list.indices, orderedEquals(expected.keys));
            expect(list, orderedEquals(expected.values));
          }
        }
      });

      test('null is a stored value distinct from a hole', () {
        final list = store.value();
        list[7] = null;
        expect(list.indices, [7]);
        expect(list.single, isNull);
        expect(list, contains(null));
        list.remove(7);
        expect(list, isEmpty);
      });
    });
  }

  test('contiguous storage does not expose a mutable set of live IDs', () {
    final list = ContiguousSparseList<int>(preallocateSize: 1);
    list[0] = 42;
    final indices = list.indices;
    if (indices is Set<int>) {
      expect(() => indices.add(1000), throwsUnsupportedError);
      expect(() => indices.remove(0), throwsUnsupportedError);
    }
    list[3] = 18;
    expect(indices, [0, 3]);
    expect(list, [42, 18]);
  });

  test('invalid sizes fail before allocation', () {
    expect(
        () => ContiguousSparseList<int>(preallocateSize: -1), throwsRangeError);
    expect(() => ContiguousSparseList<int>(growStep: -2), throwsRangeError);
  });

  test('fixed capacity rejects out-of-range writes without losing data', () {
    final list = ContiguousSparseList<int>(preallocateSize: 2, growStep: 0);
    list[1] = 3;
    expect(() => list[2] = 1, throwsStateError);
    expect(list[2], isNull);
    expect(list.capacity, 2);
    expect(list, [3]);
  });

  test('reserving a slot preserves existing entries and leaves a hole', () {
    final list = ContiguousSparseList<int>(preallocateSize: 2, growStep: 4);
    list[1] = 42;
    expect(() => list.ensureCapacity(-1), throwsRangeError);
    list.ensureCapacity(103);
    expect(list.capacity, 104);
    expect(list.indices, [1]);
    expect(list.single, 42);
    expect(list[103], isNull);
  });

  test('small growth steps have amortized linear total copying cost', () {
    final list = ContiguousSparseList<int>(preallocateSize: 0, growStep: 3);
    var copies = 0;
    for (var i = 0; i < 1000; i++) {
      if (list.capacity <= i) copies += list.capacity;
      list[i] = i;
      expect(list.capacity % 3, 0);
    }
    expect(copies, lessThan(3000));
    expect(list, orderedEquals(List.generate(1000, (i) => i)));
  });
}
