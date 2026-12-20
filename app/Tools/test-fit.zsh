#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
out="$1"
mkdir -p "$out/modules"
xcrun swiftc -swift-version 6 -module-cache-path "$out/modules" -O -whole-module-optimization Core/{Passage,Racing,PitRun}.swift Tools/FittingTrials.swift -o "$out/fitting"
"$out/fitting" "$out/presentation.bin"
python3 ../garage/eyebox.py "$out/presentation.bin"
