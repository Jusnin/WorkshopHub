#!/bin/bash
# Tests game recognition and installing on the Mac. Needs LCModHub (fetched if missing).
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/fetch_lcmodhub.sh
OUT="$(mktemp -d)"; trap 'rm -rf "$OUT"' EXIT
V=Vendor/LCModHub/Sources
xcrun clang -fobjc-arc -fblocks -g -Wall -Wno-deprecated-declarations -ISources -I$V -framework Foundation \
  Sources/WHGameDetector.m Sources/WHGameStore.m Sources/WHInstaller.m $V/LCMHCommon.m $V/LCMHZipArchive.m Tests/WHTests.m -lz -o "$OUT/tests"
"$OUT/tests" Resources/games.json
