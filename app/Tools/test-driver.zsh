#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
out="${1:-${TMPDIR:?}/ControlReplay}"
mkdir -p "$out/modules"
ulimit -c 0
for suite in InputReplays DriverTrials; do
    xcrun swiftc -swift-version 6 -module-cache-path "$out/modules" -D DEBUG -O -whole-module-optimization Core/{Passage,DriverInput,Grip,Racing,PitRun,PalmFixture}.swift Tools/"$suite".swift -o "$out/$suite"
    "$out/$suite" Art/Pit/Ring.json
done
