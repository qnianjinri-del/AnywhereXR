#!/bin/zsh
# SPDX-License-Identifier: MIT
# Run local regression tests without a headset, Xcode credentials or a network.
set -euo pipefail
cd "${0:A:h:h}"
export PYTHONDONTWRITEBYTECODE=1
root="${ANYWHERE_CHECK_DIR:-$PWD/.build/check}"
mkdir -p "$root"
root="${root:A}"
export CLANG_MODULE_CACHE_PATH="$root/modules"
export SWIFT_MODULECACHE_PATH="$root/modules"
ulimit -c 0
if (( $# == 0 )); then
    set -- assets arc badge core driver grip service detail motor lap charts shower
fi
for suite in "$@"; do
    print "\n—— $suite ——"
    case "$suite" in
        assets)
            python3 checks/test_assets.py
            python3 tools/assets.py --verify ;;
        arc)
            xcrun swiftc -swift-version 6 -O -D DEBUG -whole-module-optimization \
                app/Core/*.swift checks/TestArc.swift -o "$root/flight"
            "$root/flight" "$root/route.f32" ;;
        badge)
            mkdir -p "$root/preview"
            xcrun swiftc -swift-version 6 -O app/App/BadgeRaster.swift checks/TestBadge.swift -o "$root/livery"
            "$root/livery" "$PWD/app/Art/Pit" "$root/preview" ;;
        core|driver|grip|service|detail|motor|lap|charts|shower|fit)
            zsh "app/Tools/test-$suite.zsh" "$root/$suite" ;;
        *)
            print -u2 "Unknown test suite: $suite"
            exit 2 ;;
    esac
done
print "\nAll requested suites passed."
