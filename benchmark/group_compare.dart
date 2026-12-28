import 'numeric_compare.dart' show NumericVariant, compareNumeric, enttVariants;

/// Compare ordered and grouped pairs with fresh and reused components.
Future<void> main(List<String> args) =>
    compareNumeric(args, 'group_compare.dart', const [
      NumericVariant('before', 'before', 'query2'),
      NumericVariant('beforeBatch', 'before', 'query2Batch', '--batch'),
      NumericVariant('ordered', 'ordered', 'query2'),
      NumericVariant('orderedBatch', 'ordered', 'query2Batch', '--batch'),
      NumericVariant('dense', 'group', 'group2'),
      NumericVariant('denseBatch', 'group', 'group2Batch', '--batch'),
      ...enttVariants,
    ]);
