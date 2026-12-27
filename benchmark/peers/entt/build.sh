#!/usr/bin/env bash
# Build out of tree. Pass an existing directory for an offline rebuild.
set -euo pipefail
target=${2:-runtime}
if [[ "$target" != runtime && "$target" != queries ]]; then
  echo "Usage: build.sh OUT [runtime|queries]" >&2
  exit 2
fi
out=${1:-$(mktemp -d)}
mkdir -p "$out/entt"
out=$(cd "$out" && pwd)
version=4.0.0
sha=eedcb83fedffe640334ef69a0647625a186cf1daeb333b21b0a1445f01e89b6c
header="$out/entt/entt.hpp"
if [[ ! -f "$header" ]]; then
  curl -fsSL "https://raw.githubusercontent.com/skypjack/entt/v$version/single_include/entt/entt.hpp" -o "$header.tmp"
  mv "$header.tmp" "$header"
fi
printf '%s  %s\n' "$sha" "$header" | shasum -a 256 --check >&2
clang++ -std=c++20 -O3 -DNDEBUG -ffp-contract=off -Wall -Wextra \
  -I "$out" "$(dirname "$0")/$target.cpp" -o "$out/$target"
printf '%s\n' "$out/$target"
