#!/bin/bash
# Builds "build/Task Switcher.app" from the Swift package.
#
#   scripts/build-app.sh                 # release build
#   SIGN_IDENTITY="My Dev Cert" scripts/build-app.sh
#
# macOS ties the Accessibility and Screen Recording permissions to the app's code signature. An
# ad-hoc signature changes on every build, so the permissions would be lost on each rebuild. With the
# identity from scripts/create-signing-identity.sh (used automatically when present) or any other
# stable one, they survive rebuilds.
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
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"  # drawn by scripts/make-icon.swift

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
