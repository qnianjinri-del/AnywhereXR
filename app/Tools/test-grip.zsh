#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
out="${1:-${TMPDIR:-/tmp}/Anywhere-check}"
mkdir -p "$out"
xcrun swiftc -swift-version 6 -module-cache-path "$out/modules" -D DEBUG -O -whole-module-optimization Core/Passage.swift Core/Grip.swift Core/DriverInput.swift Core/Racing.swift Core/PitRun.swift Core/PalmFixture.swift Tools/GripTrials.swift -o "$out/grip-test"
"$out/grip-test" "${PIT_ART:-$PWD/Art/Pit}/Ring.json"
