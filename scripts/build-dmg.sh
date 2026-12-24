#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

NAME="Task Switcher"
VOLUME="/Volumes/$NAME"
if [ -e "$VOLUME" ]; then
    echo "Eject \"$NAME\" first: $VOLUME is in use." >&2
    exit 1
fi

ARCHS="arm64 x86_64" scripts/build-app.sh

VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)"
DMG="build/TaskSwitcher-$VERSION.dmg"
WORK="$(mktemp -d)"
cleanup() {
    if [ -e "$VOLUME" ]; then hdiutil detach "$VOLUME" -force -quiet || true; fi
    rm -rf "$WORK"
}
trap cleanup EXIT

STAGE="$WORK/stage"
mkdir -p "$STAGE/.background"
ditto "build/$NAME.app" "$STAGE/$NAME.app"
ln -s /Applications "$STAGE/Applications"
cp Resources/dmg-background.tiff "$STAGE/.background/background.tiff"

hdiutil create -quiet -volname "$NAME" -srcfolder "$STAGE" -fs HFS+ -format UDRW "$WORK/layout.dmg"
hdiutil attach -quiet -readwrite -noverify -noautoopen "$WORK/layout.dmg"

osascript <<EOF
tell application "Finder"
    tell disk "$NAME"
        open
        set theWindow to container window
        set current view of theWindow to icon view
        set toolbar visible of theWindow to false
        set statusbar visible of theWindow to false
        set bounds of theWindow to {200, 120, 800, 548}
        set theOptions to icon view options of theWindow
        set arrangement of theOptions to not arranged
        set icon size of theOptions to 128
        set text size of theOptions to 13
        set background picture of theOptions to file ".background:background.tiff"
        set position of item "$NAME.app" to {150, 190}
        set position of item "Applications" to {450, 190}
        update without registering applications
        delay 1
        close
    end tell
end tell
EOF

for _ in {1..20}; do
    [ -s "$VOLUME/.DS_Store" ] && break
    sleep 0.5
done
[ -s "$VOLUME/.DS_Store" ] || { echo "Finder did not save the window layout." >&2; exit 1; }
rm -rf "$VOLUME/.fseventsd"
sync
for _ in {1..10}; do
    hdiutil detach -quiet "$VOLUME" && break
    sleep 1
done
[ ! -e "$VOLUME" ] || { echo "Could not eject $VOLUME." >&2; exit 1; }

rm -f "$DMG"
hdiutil convert -quiet "$WORK/layout.dmg" -format UDZO -imagekey zlib-level=9 -o "$DMG"
hdiutil verify -quiet "$DMG"
echo "Built $(pwd)/$DMG"
