#!/bin/sh
# Builds dialkit-save if its sources changed, then starts it in the background for $1,
# unless it's already running for that folder. Run by xcode-pre-build.sh in the background,
# with a clean environment.
ROOT="$1"
[ -n "${DEVELOPER_DIR:-}" ] || unset DEVELOPER_DIR
HERE="$(cd "$(dirname "$0")" && pwd)"
BUILD="$HOME/Library/Application Support/DialKitSave/build"
mkdir -p "$BUILD"

if swift build -c release --package-path "$HERE" --scratch-path "$BUILD" --product dialkit-save > "$BUILD.log" 2>&1; then
  "$BUILD/release/dialkit-save" start --root "$ROOT"
else
  echo "[dialkit] $(date): couldn't build dialkit-save. See $BUILD.log"
fi
exit 0
