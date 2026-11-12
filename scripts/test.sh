#!/bin/sh
# Builds and runs only the BossCore test target: no ClaudeBoss app, no SwiftTerm, so a
# UI edit (yours or another team's) neither slows nor breaks the unit tests.
# Build the app separately: `swift build` (debug) or scripts/bundle.sh (release .app).
# Command Line Tools ship the swift-testing macro plugin in a subfolder SwiftPM
# does not always find; point at it explicitly so tests run without Xcode.
set -eu
cd "$(dirname "$0")/.."
P="-Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing"
# ponytail: `swift test` alone always builds every target; `--build-tests` cannot be
# combined with `--target`, so build the test target, then run it without rebuilding.
swift build --target BossCoreTests $P
swift test --skip-build $P "$@"
