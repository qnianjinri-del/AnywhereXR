#!/bin/zsh
set -eu
cd "${0:A:h:h}"
out="${1:-${TMPDIR:-/tmp}/AnywhereXR-service}"
mkdir -p "$out"
xcrun swiftc -swift-version 6 -module-cache-path "$out/modules" -O -whole-module-optimization Core/{Passage,Surface,Hands,Restoration,Return,ServiceHands}.swift Tools/TestService.swift -o "$out/touch"
"$out/touch"
