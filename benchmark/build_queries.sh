#!/usr/bin/env bash
# Run from the repository root after dart pub get.
set -euo pipefail
out=$(mktemp -d)
out=$(cd "$out" && pwd)
echo "Building query comparison in $out" >&2

dart compile exe benchmark/queries.dart -o "$out/queries" >&2
entt=$(bash benchmark/peers/entt/build.sh "${DENTITY_ENTT_CACHE:-$out/entt-build}" queries)
cp "$entt" "$out/entt-queries"
printf '%s\n' "$out"
