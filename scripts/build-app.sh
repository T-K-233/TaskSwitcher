#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIGURATION="${CONFIGURATION:-release}"
ARCHS="${ARCHS:-$(uname -m)}"
build() {
    swift build -c "$CONFIGURATION" --triple "$1-apple-macosx14.0" --scratch-path ".build/$1" "${@:2}"
}
JOBS=()
for ARCH in $ARCHS; do
    build "$ARCH" &
    JOBS+=($!)
done
for JOB in "${JOBS[@]}"; do wait "$JOB"; done
BINARIES=()
for ARCH in $ARCHS; do
    BINARIES+=("$(build "$ARCH" --show-bin-path)/TaskSwitcher")
done

APP="build/Task Switcher.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create "${BINARIES[@]}" -output "$APP/Contents/MacOS/TaskSwitcher"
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
