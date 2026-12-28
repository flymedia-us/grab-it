#!/usr/bin/env bash
# Build a styled drag-to-Applications DMG from an already-built Grab It.app.
#
# Usage:
#   scripts/package-dmg.sh <Grab It.app> <output.dmg>
set -euo pipefail

if [[ $# -ne 2 ]]; then
  echo "usage: $0 <Grab It.app> <output.dmg>" >&2
  exit 2
fi

APP_SRC=$1
DMG_OUT=$2

if [[ ! -d "$APP_SRC" ]]; then
  echo "error: app bundle not found: $APP_SRC" >&2
  exit 1
fi

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BACKGROUND=$ROOT/packaging/dmg/background@2x.png
SETTINGS=$ROOT/packaging/dmg/settings.py
REQUIREMENTS=$ROOT/packaging/dmg/requirements.txt
ICONSET_SRC=$ROOT/App/Assets.xcassets/AppIcon.appiconset

if [[ ! -f "$BACKGROUND" ]]; then
  echo "error: missing $BACKGROUND — run packaging/dmg/render-background.swift" >&2
  exit 1
fi
if [[ ! -f "$SETTINGS" ]]; then
  echo "error: missing $SETTINGS" >&2
  exit 1
fi

STAGE=$(mktemp -d "${TMPDIR:-/tmp}/grabit-dmg.XXXXXX")
cleanup() { rm -rf "$STAGE"; }
trap cleanup EXIT

mkdir -p "$STAGE/source"
ditto "$APP_SRC" "$STAGE/source/Grab It.app"

# GPLv3 requires the license to accompany the binary. Keep it inside the
# bundle so the DMG window stays a clean drag-and-drop of the app. Do not
# overwrite an already-embedded copy: that would break a Developer ID
# signature (release builds bundle LICENSE before codesign).
if [[ -f "$ROOT/LICENSE" && ! -f "$STAGE/source/Grab It.app/Contents/Resources/LICENSE" ]]; then
  mkdir -p "$STAGE/source/Grab It.app/Contents/Resources"
  cp "$ROOT/LICENSE" "$STAGE/source/Grab It.app/Contents/Resources/LICENSE"
fi

# Volume icon: iconutil expects canonical icon_<N>x<N>.png and @2x names.
ICONSET=$STAGE/AppIcon.iconset
mkdir -p "$ICONSET"
for size in 16x16 32x32 128x128 256x256 512x512; do
  cp "$ICONSET_SRC/icon_${size}@1x.png" "$ICONSET/icon_${size}.png"
  cp "$ICONSET_SRC/icon_${size}@2x.png" "$ICONSET/icon_${size}@2x.png"
done
iconutil -c icns -o "$STAGE/AppIcon.icns" "$ICONSET"

echo "==> Installing dmgbuild (ephemeral venv)"
python3 -m venv "$STAGE/venv"
"$STAGE/venv/bin/pip" install --quiet --disable-pip-version-check -r "$REQUIREMENTS"

mkdir -p "$(dirname "$DMG_OUT")"
rm -f "$DMG_OUT"

# Icon coordinates are window points and must match the chevron in
# packaging/dmg/render-background.swift.
echo "==> Building DMG"
"$STAGE/venv/bin/dmgbuild" \
  -s "$SETTINGS" \
  -D "app=$STAGE/source/Grab It.app" \
  -D "icon=$STAGE/AppIcon.icns" \
  -D "background=$BACKGROUND" \
  "Grab It" \
  "$DMG_OUT"

echo "wrote $DMG_OUT"
