#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
output="${1:-${TMPDIR:-/tmp}/watergate-geometry}"
mkdir -p "$output"
xcrun swiftc -swift-version 6 -O -whole-module-optimization Core/*.swift Tests/*.swift -o "$output/test-gate"
"$output/test-gate" "$PWD/Art" "$output"
