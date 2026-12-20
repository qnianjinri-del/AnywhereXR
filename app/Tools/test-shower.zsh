#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
out="$1"
mkdir -p "$out"
ulimit -c 0
xcrun swiftc -swift-version 6 -module-cache-path "$out/modules" -O -whole-module-optimization Core/Passage.swift Core/Surface.swift Core/Shower.swift Tools/TryShower.swift -o "$out/rain-test"
"$out/rain-test"
