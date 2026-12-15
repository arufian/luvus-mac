#!/usr/bin/env bash
# Regenerate Tests/LuvusCoreTests/Fixtures/wire-fixtures.txt from a Luvus
# checkout that has tools/luvus-fixture-test.patch applied:
#   git -C ~/src/luvus apply "$PWD/tools/luvus-fixture-test.patch"
#   scripts/regen-fixtures.sh ~/src/luvus
set -euo pipefail

APP_DIR="$(cd "$(dirname "$0")/.." && pwd)"
LUVUS_DIR="$(cd "${1:?usage: scripts/regen-fixtures.sh <luvus checkout>}" && pwd)"
FIXTURES="$APP_DIR/Tests/LuvusCoreTests/Fixtures/wire-fixtures.txt"

if ! grep -q 'LUVUS_SWIFT_FIXTURES' "$LUVUS_DIR/src/ipc/protocol.rs"; then
  echo "error: apply tools/luvus-fixture-test.patch to $LUVUS_DIR first" >&2
  exit 1
fi

LUVUS_SWIFT_FIXTURES="$FIXTURES" cargo test --manifest-path "$LUVUS_DIR/Cargo.toml" \
  --bin luvus swift_client_wire_fixtures
echo "Updated $FIXTURES ($(sed -n 's/^protocol_version //p' "$FIXTURES"))"
git -C "$APP_DIR" diff --stat -- "$FIXTURES" 2>/dev/null || true
