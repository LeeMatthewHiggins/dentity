#!/usr/bin/env bash
# Compare with the lifecycle branch that introduced reusable batches.
set -euo pipefail
out=$(mktemp -d)
out=$(cd "$out" && pwd)
base=${DENTITY_GROUP_BASE:-6f26d81a42351cc7091f01f07c1471650bc29fbd}
mkdir "$out/baseline"
git archive "$base" pubspec.yaml lib benchmark/{runtime,query,numeric,lifecycle}.dart \
  | tar -xf - -C "$out/baseline"
(
  cd "$out/baseline"
  dart pub get --offline
  dart compile exe -Dobjects=true benchmark/lifecycle.dart -o "$out/before"
) >&2
dart compile exe -Dobjects=true benchmark/lifecycle.dart -o "$out/ordered" >&2
dart compile exe benchmark/group.dart -o "$out/group" >&2
entt=$(bash benchmark/peers/entt/build.sh "${DENTITY_ENTT_CACHE:-$out/entt-build}")
cp "$entt" "$out/entt"
printf '%s\n' "$out"
