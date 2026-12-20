#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
out="$1"
mkdir -p "$out"
ulimit -c 0
xcrun swiftc -swift-version 6 -module-cache-path "$out/modules" -O -whole-module-optimization Core/Passage.swift Core/Surface.swift Core/Racing.swift Core/PitRun.swift Core/PitCharts.swift Tools/TryCharts.swift -o "$out/charts-test"
"$out/charts-test"
