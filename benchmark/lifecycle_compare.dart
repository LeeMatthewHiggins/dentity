import 'numeric_compare.dart' show NumericVariant, compareNumeric, enttVariants;

/// Compare Dentity 2.0.0, ordinary creation, component reuse and batched
/// replacement with the same workloads, checksums and EnTT controls.
Future<void> main(List<String> args) {
  return compareNumeric(args, 'lifecycle_compare.dart', const [
    NumericVariant('baselineObjects', 'object-base', 'query2'),
    NumericVariant('currentObjects', 'object-current', 'query2'),
    NumericVariant('batchObjects', 'object-current', 'query2Batch', '--batch'),
    NumericVariant('baselinePacked', 'base', 'packed'),
    NumericVariant('currentPacked', 'current', 'packed'),
    NumericVariant('reusePacked', 'current', 'packedReuse', '--reuse'),
    NumericVariant('batchPacked', 'current', 'packedBatch', '--batch'),
    ...enttVariants,
  ]);
}
