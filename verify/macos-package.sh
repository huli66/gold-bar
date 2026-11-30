#!/bin/bash
# Run on a clean, disposable Apple Silicon runner with an interactive desktop.
set -euo pipefail
image=$1
version=$2
app=/Applications/GoldBar.app
[[ ! -e "$app" ]]
mount=$(mktemp -d)
hdiutil attach "$image" -readonly -nobrowse -mountpoint "$mount"
trap 'hdiutil detach "$mount" >/dev/null' EXIT
[[ $(readlink "$mount/Applications") == /Applications ]]
python - "$mount/.DS_Store" <<'PY'
import sys
from ds_store import DSStore
with DSStore.open(sys.argv[1], "r") as layout:
    left = layout["GoldBar.app"]["Iloc"]
    right = layout["Applications"]["Iloc"]
    assert left[0] < right[0] and left[1] == right[1], (left, right)
PY
ditto "$mount/GoldBar.app" "$mount/Applications/GoldBar.app"
hdiutil detach "$mount"
trap - EXIT
codesign --verify --strict --deep "$app"
codesign -dv "$app" 2>&1 | grep -F 'Signature=adhoc'
[[ $(lipo -archs "$app/Contents/MacOS/goldbar") == arm64 ]]
cmp goldbar/assets/GoldBar.icns "$app/Contents/Resources/GoldBar.icns"
plist="$app/Contents/Info.plist"
[[ $(plutil -extract CFBundleIdentifier raw "$plist") == local.goldbar ]]
[[ $(plutil -extract CFBundleShortVersionString raw "$plist") == "$version" ]]
[[ $(plutil -extract CFBundleVersion raw "$plist") == "$version" ]]
swiftc verify/macos-login.swift -o "$RUNNER_TEMP/verify-login"
open --stderr "$RUNNER_TEMP/goldbar-menu.log" "$app" --args -v
if ! result=$("$RUNNER_TEMP/verify-login" 2>&1); then
    echo "::error::$result"
    echo "::error::$(grep -F 'GoldBar login' "$RUNNER_TEMP/goldbar-menu.log" | tail -15 | tr '\n' ' ')"
    exit 1
fi
echo "$result"
