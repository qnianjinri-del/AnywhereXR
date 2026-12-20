#!/bin/zsh
set -eu
cd "${0:A:h:h}"
out="${1:-${TMPDIR:-/tmp}/AnywhereXR-motor}"
mkdir -p "$out"
ulimit -c 0
xcrun swiftc -swift-version 6 -module-cache-path "$out/modules" -O -whole-module-optimization Core/{Passage,Racing,PitRun,PowerStroke}.swift Tools/TestMotor.swift -o "$out/test-motor"
"$out/test-motor" "$PWD/Art/Pit/Pit.json"
