/// A collection keyed by nonnegative entity IDs, in insertion order.
///
/// Reads of absent IDs return null and removing them is a no-op. Check
/// [indices] to distinguish a stored null from a hole when [T] is nullable.
/// [elementAt] takes an iteration offset, whereas `[]` takes an entity ID.
abstract class SparseList<T> extends Iterable<T> {
  /// The exact value type accepted by this store.
  Type get elementType => T;

  void operator []=(int index, T component);
  T? operator [](int index);
  void remove(int index);
  Iterable<int> get indices;
  Iterable<T> get values;
  void clear();
}
