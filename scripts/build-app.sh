#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIGURATION="${CONFIGURATION:-release}"
swift build -c "$CONFIGURATION"
BIN_DIR="$(swift build -c "$CONFIGURATION" --show-bin-path)"

APP="build/Task Switcher.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/TaskSwitcher" "$APP/Contents/MacOS/TaskSwitcher"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

LOCAL_IDENTITY="Task Switcher Local Signing"
IDENTITY="${SIGN_IDENTITY:-}"
if [ -z "$IDENTITY" ] && security find-certificate -c "$LOCAL_IDENTITY" >/dev/null 2>&1; then
    IDENTITY="$LOCAL_IDENTITY"
fi
if [ -z "$IDENTITY" ]; then
    echo "Signing ad-hoc: permissions reset on every rebuild (run scripts/create-signing-identity.sh to fix)."
fi
codesign --force --options runtime --sign "${IDENTITY:--}" "$APP"
echo "Built $(pwd)/$APP"
