#!/usr/bin/env bash
# Run from the repository root after dart pub get. Keep the release tree
# alongside the executables for the separate VM allocation probe.
set -euo pipefail
release=21abedd55f9091baed72051324ec47e0c8edf786
out=$(mktemp -d)
out=$(cd "$out" && pwd)
echo "Building lifecycle comparison in $out" >&2

baseline="$out/baseline-src"
mkdir "$baseline"
git archive "$release" lib pubspec.yaml \
  benchmark/{runtime,query,numeric,mixed,allocations,churn_allocations}.dart \
  | tar -xf - -C "$baseline"
# Apply the same extended VM sampling window to the released library.
cp benchmark/{allocations,churn_allocations,lifecycle_allocations}.dart "$baseline/benchmark/"
cp "$baseline/benchmark/numeric.dart" "$baseline/benchmark/lifecycle.dart"
(
  cd "$baseline"
  dart pub get --offline
  dart compile exe benchmark/numeric.dart -o "$out/base"
  dart compile exe benchmark/query.dart -o "$out/object-base"
) >&2

dart compile exe benchmark/lifecycle.dart -o "$out/current" >&2
dart compile exe -Dobjects=true benchmark/lifecycle.dart -o "$out/object-current" >&2
entt=$(bash benchmark/peers/entt/build.sh "${DENTITY_ENTT_CACHE:-$out/entt-build}")
cp "$entt" "$out/entt"
printf '%s\n' "$out"
