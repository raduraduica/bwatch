#!/bin/zsh
# Builds BWatch in Release mode and packs it into dist/BWatch-<version>.dmg:
# a disk image with the app, an Applications shortcut and an arrow background.
# Usage: tool/make_installer.sh [--skip-build]
set -euo pipefail

ROOT=${0:A:h:h}
cd "$ROOT"
export PATH="/opt/homebrew/bin:$PATH:$HOME/Projects/flutter/sdk/bin"

VERSION=$(grep -E '^version:' pubspec.yaml | sed -E 's/version: *([^+]+).*/\1/')
APP="build/macos/Build/Products/Release/BWatch.app"
DIST="$ROOT/dist"
WORK="$DIST/.work"
VOL="BWatch"
OUT="$DIST/BWatch-$VERSION.dmg"

if [[ "${1:-}" != "--skip-build" ]]; then
  echo "▸ Building BWatch $VERSION (Release)…"
  flutter build macos --release | grep -E "Built|rror" || true
fi
[[ -d "$APP" ]] || { echo "No $APP – build first." >&2; exit 1; }

echo "▸ Preparing the disk image contents…"
rm -rf "$WORK" && mkdir -p "$WORK/stage/.background"
ditto "$APP" "$WORK/stage/BWatch.app"
ln -s /Applications "$WORK/stage/Applications"

swift tool/make_dmg_background.swift "$WORK/bg@2x.png" >/dev/null
sips -z 400 660 "$WORK/bg@2x.png" --out "$WORK/bg.png" >/dev/null
tiffutil -cathidpicheck "$WORK/bg.png" "$WORK/bg@2x.png" -out "$WORK/stage/.background/background.tiff" >/dev/null 2>&1

echo "▸ Creating the disk image…"
# Unmount a leftover volume with the same name from an earlier run.
for d in /Volumes/"$VOL"*(N); do hdiutil detach "$d" -force -quiet || true; done
hdiutil create -quiet -volname "$VOL" -srcfolder "$WORK/stage" -fs HFS+ -format UDRW -ov "$WORK/rw.dmg"
DEV=$(hdiutil attach -readwrite -noverify -noautoopen "$WORK/rw.dmg" | grep -E '^/dev/' | head -1 | awk '{print $1}')
MNT="/Volumes/$VOL"

echo "▸ Arranging the window…"
if ! osascript <<EOF
tell application "Finder"
  tell disk "$VOL"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 120, 860, 548}
    set opts to the icon view options of container window
    set arrangement of opts to not arranged
    set icon size of opts to 112
    set text size of opts to 13
    set background picture of opts to file ".background:background.tiff"
    set position of item "BWatch.app" of container window to {170, 200}
    set position of item "Applications" of container window to {490, 200}
    update without registering applications
    delay 1
    close
  end tell
end tell
EOF
then
  echo "  (Finder layout skipped: allow your terminal to control Finder for the arranged window)" >&2
fi

# Use the app icon as the disk's icon.
cp "$WORK/stage/BWatch.app/Contents/Resources/AppIcon.icns" "$MNT/.VolumeIcon.icns"
SetFile -a C "$MNT" 2>/dev/null || true
rm -rf "$MNT/.fseventsd" "$MNT/.Trashes" 2>/dev/null || true
chmod -Rf go-w "$MNT" || true
sync
hdiutil detach "$DEV" -quiet || hdiutil detach "$DEV" -force -quiet

echo "▸ Compressing…"
rm -f "$OUT"
hdiutil convert -quiet "$WORK/rw.dmg" -format UDZO -imagekey zlib-level=9 -o "$OUT"
rm -rf "$WORK"
hdiutil verify -quiet "$OUT"
echo "✓ $OUT ($(du -h "$OUT" | cut -f1))"
