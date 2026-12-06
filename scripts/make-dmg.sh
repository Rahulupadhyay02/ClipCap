#!/usr/bin/env bash
#
# Packages build/ClipCap.app into a drag-to-Applications disk image.
# Run ./scripts/build-app.sh first.
#
set -euo pipefail

cd "$(dirname "$0")/.."
VERSION="${VERSION:-$(cat VERSION)}"
APP="build/ClipCap.app"
DMG="build/ClipCap-$VERSION.dmg"
STAGING="build/dmg-staging"

[[ -d "$APP" ]] || { echo "error: $APP not found — run scripts/build-app.sh first" >&2; exit 1; }

rm -rf "$STAGING" "$DMG"
mkdir -p "$STAGING"
ditto "$APP" "$STAGING/ClipCap.app"
ln -s /Applications "$STAGING/Applications"

hdiutil create \
  -volname "ClipCap $VERSION" \
  -srcfolder "$STAGING" \
  -fs HFS+ \
  -format UDZO \
  -imagekey zlib-level=9 \
  -ov \
  "$DMG"

rm -rf "$STAGING"
echo "==> Created $DMG"
shasum -a 256 "$DMG"
