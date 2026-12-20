#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
out="${1:-${TMPDIR:-/tmp}/AnywhereXR-lap}"
mkdir -p "$out"
xcrun swiftc -swift-version 6 -module-cache-path "$out/modules" -O -whole-module-optimization Core/Passage.swift Core/Racing.swift Core/PitRun.swift Tools/LapTest.swift -o "$out/six"
"$out/six" "${PIT_ART:-$PWD/Art/Pit}/Ring.json" "$out/six.tsv"
