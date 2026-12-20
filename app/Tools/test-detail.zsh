#!/bin/zsh
set -eu
cd "${0:A:h:h}"
out="${1:-${TMPDIR:-/tmp}/AnywhereXR-detail}"
mkdir -p "$out"
ulimit -c 0
xcrun swiftc -swift-version 6 -module-cache-path "$out/modules" -O -whole-module-optimization Core/{Passage,Surface,Hands,Restoration,Return,Racing,PitRun,ServiceHands,DetailGroup}.swift Tools/TestDetail.swift -o "$out/test-detail"
"$out/test-detail" "$PWD/Art/Pit/Pit.json" "$PWD/Art/Pit/Pit.bin" "$out/detail.csv"
