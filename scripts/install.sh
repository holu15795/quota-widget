#!/bin/sh
# Builds Quota Widget, puts it in /Applications and opens it. Run again to update.
set -eu
cd "$(dirname "$0")/.."
./scripts/build-app.sh
target="/Applications/Quota Widget.app"
if [ -e "$target" ]; then
  # Only ever replace our own app.
  id=$(defaults read "$target/Contents/Info" CFBundleIdentifier 2>/dev/null || true)
  [ "$id" = "local.quota-widget" ] || { echo "Another app is already at $target" >&2; exit 1; }
  pkill -f "^$target/Contents/MacOS/QuotaWidget" || true
  sleep 1
  rm -rf "$target"
fi
ditto "build/Quota Widget.app" "$target"
open "$target"
echo "Installed: $target"
