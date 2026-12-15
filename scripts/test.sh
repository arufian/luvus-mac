#!/usr/bin/env bash
# Build tests serially (avoids an intermittent Swift Testing macro-plugin race
# with CommandLineTools), run unit tests, and run E2E when a binary is given:
#   scripts/test.sh                      # unit tests only
#   scripts/test.sh ~/src/luvus/target/debug/luvus /opt/homebrew/bin/luvus
# Each E2E run uses its own temporary LUVUS_HOME; inherited socket/session
# selectors are removed so a running Luvus server is never touched.
set -euo pipefail

cd "$(dirname "$0")/.."
swift build --build-tests -j 1
swift test --skip-build --filter LuvusCoreTests

for binary in "$@"; do
  binary="$(cd "$(dirname "$binary")" && pwd)/$(basename "$binary")"
  echo "== E2E with $binary"
  env -u LUVUS_SOCKET_PATH -u LUVUS_SESSION LUVUS_E2E_BINARY="$binary" \
    swift test --skip-build --filter LuvusE2ETests
done
