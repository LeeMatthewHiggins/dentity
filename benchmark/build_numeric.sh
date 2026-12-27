#!/usr/bin/env bash
# Run from the repository root after dart pub get. Only the scratch trees
# below receive source overlays. Each uses the same movement harness.
set -euo pipefail
baseline=c5330ab5616ab3ab1393c07eaf46f07e5f3bce34
out=$(mktemp -d)
out=$(cd "$out" && pwd)
echo "Building comparison in $out" >&2

prepare_tree() {
  local tree="$out/$1-src"
  mkdir -p "$tree/benchmark"
  git archive "$baseline" lib pubspec.yaml | tar -xf - -C "$tree"
  cp benchmark/{runtime,query,mixed,allocations,churn_allocations}.dart "$tree/benchmark/"
  # The ordinary probe needs no symbols from the packed implementation.
  cp benchmark/query.dart "$tree/benchmark/numeric.dart"
  (cd "$tree" && dart pub get --offline >&2)
}

compile_case() {
  local tree=$1 source=$2 name=$3
  (cd "$tree" && dart compile exe "benchmark/$source.dart" -o "$out/$name" >&2)
}

prepare_tree baseline
prepare_tree packed
prepare_tree queues
packed="$out/packed-src"
queues="$out/queues-src"

# The packed-only control adds just the packed store, its extension and
# their library directives. The queue control needs typed links only.
cp lib/src/component/packed_vector.dart "$packed/lib/src/component/"
cp benchmark/numeric.dart "$packed/benchmark/"
cp lib/src/component/component.dart "$queues/lib/src/component/"
cp lib/src/entity/entity.dart "$queues/lib/src/entity/"
for tree in "$packed" "$queues"; do
  {
    echo "import 'dart:typed_data';"
    if [[ "$tree" == "$packed" ]]; then
      awk '{ print } /^part .*component.dart/ { print "part \047../component/packed_vector.dart\047;" }' \
        "$out/baseline-src/lib/src/world/world.dart"
    else
      cat "$out/baseline-src/lib/src/world/world.dart"
    fi
  } > "$tree/lib/src/world/world.dart"
done

compile_case "$out/baseline-src" query baseline
compile_case "$packed" numeric packed-only
compile_case "$queues" query queues
compile_case . query optimized-objects
compile_case . numeric combined
compile_case "$out/baseline-src" mixed baseline-mixed
compile_case . mixed optimized-mixed
entt=$(bash benchmark/peers/entt/build.sh "${DENTITY_ENTT_CACHE:-$out/entt-build}")
cp "$entt" "$out/entt"
printf '%s\n' "$out"
