#!/bin/sh
# Run by your scheme's Build pre-action in Debug builds (see DialKit's README). It:
#  1. makes sure your project has a save key in .dialkit/save-key, readable only by you,
#  2. builds the dialkit-save helper if needed and starts it in the background, with no Terminal window.
# Your app build never waits for the helper: the first helper build takes a few minutes, and
# Save changes appears once it's running. Its log is ~/Library/Logs/DialKitSave.log.
set -u

if [ "${CONFIGURATION:-}" != "Debug" ]; then
  exit 0
fi

ROOT="${DIALKIT_SAVE_ROOT:-$SRCROOT}"
KEY="$ROOT/.dialkit/save-key"
HERE="$(cd "$(dirname "$0")" && pwd)"
LOG="$HOME/Library/Logs/DialKitSave.log"

# 1. The key: 32 random bytes as hex. The helper keeps .dialkit/ out of git when it starts.
if [ ! -s "$KEY" ]; then
  mkdir -p "$ROOT/.dialkit" && chmod 700 "$ROOT/.dialkit"
  ( umask 077
    od -An -tx1 -N32 /dev/urandom | tr -d ' \n' > "$KEY.tmp" && echo >> "$KEY.tmp" && mv "$KEY.tmp" "$KEY" )
fi

# 2. The helper, detached so it outlives this build and opens no window. It runs as part of
#    Xcode, so it can read your project wherever it lives (even in Downloads or Documents).
#    A clean environment keeps the iOS build settings out of the Mac helper's build, and each
#    argument is passed as its own word, never through a shell string.
mkdir -p "$(dirname "$LOG")"
env -i HOME="$HOME" PATH=/usr/bin:/bin:/usr/sbin:/sbin DEVELOPER_DIR="${DEVELOPER_DIR:-}" \
  nohup /bin/sh "$HERE/start-helper.sh" "$ROOT" >> "$LOG" 2>&1 < /dev/null &
exit 0
