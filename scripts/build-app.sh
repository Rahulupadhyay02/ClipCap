#!/usr/bin/env bash
#
# Builds ClipCap.app (Universal: Apple Silicon + Intel) into ./build.
#
#   ./scripts/build-app.sh                 # universal release build
#   ARCHS=arm64 ./scripts/build-app.sh     # faster, current-arch-only build
#   VERSION=1.2.0 BUILD_NUMBER=42 ./scripts/build-app.sh
#
# Optional:
#   SPARKLE_PUBLIC_KEY   EdDSA public key for Sparkle updates (enables the updater)
#   CODESIGN_IDENTITY    "Developer ID Application: …" (defaults to ad-hoc "-")
#
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)"

VERSION="${VERSION:-$(cat VERSION)}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
ARCHS="${ARCHS:-arm64 x86_64}"
SPARKLE_PUBLIC_KEY="${SPARKLE_PUBLIC_KEY:-}"
CODESIGN_IDENTITY="${CODESIGN_IDENTITY:--}"

ARCH_FLAGS=()
for arch in $ARCHS; do
  ARCH_FLAGS+=(--arch "$arch")
done

echo "==> Building ClipCap $VERSION ($BUILD_NUMBER) for: $ARCHS"
swift build -c release "${ARCH_FLAGS[@]}"
BIN_DIR="$(swift build -c release "${ARCH_FLAGS[@]}" --show-bin-path)"

APP="$ROOT/build/ClipCap.app"
CONTENTS="$APP/Contents"
echo "==> Assembling $APP"
rm -rf "$APP"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources" "$CONTENTS/Frameworks"

cp "$BIN_DIR/ClipCap" "$CONTENTS/MacOS/ClipCap"
cp "$ROOT/Resources/AppIcon.icns" "$CONTENTS/Resources/AppIcon.icns"

# Info.plist with version and (optional) Sparkle key filled in.
sed -e "s|__VERSION__|$VERSION|g" \
    -e "s|__BUILD__|$BUILD_NUMBER|g" \
    -e "s|__SPARKLE_PUBLIC_KEY__|$SPARKLE_PUBLIC_KEY|g" \
    "$ROOT/Resources/Info.plist" > "$CONTENTS/Info.plist"
plutil -lint "$CONTENTS/Info.plist" >/dev/null

# Embed Sparkle.framework.
SPARKLE_FW="$(find "$BIN_DIR" "$ROOT/.build/artifacts" -maxdepth 6 -name Sparkle.framework -type d 2>/dev/null | grep -v '/Versions/' | head -n 1 || true)"
if [[ -z "$SPARKLE_FW" ]]; then
  # The xcframework slice used by SwiftPM.
  SPARKLE_FW="$(find "$ROOT/.build/artifacts" -path '*macos-arm64_x86_64/Sparkle.framework' -type d 2>/dev/null | head -n 1 || true)"
fi
if [[ -z "$SPARKLE_FW" ]]; then
  echo "error: Sparkle.framework not found" >&2
  exit 1
fi
ditto "$SPARKLE_FW" "$CONTENTS/Frameworks/Sparkle.framework"

# SwiftPM resource bundles (e.g. GRDB's privacy manifest).
shopt -s nullglob
for bundle in "$BIN_DIR"/*.bundle; do
  ditto "$bundle" "$CONTENTS/Resources/$(basename "$bundle")"
done
shopt -u nullglob

echo "==> Code signing ($CODESIGN_IDENTITY)"
SIGN_ARGS=(--force --sign "$CODESIGN_IDENTITY")
if [[ "$CODESIGN_IDENTITY" != "-" ]]; then
  SIGN_ARGS+=(--options runtime --timestamp)
fi
# Sign inside-out: Sparkle's helpers, the framework, then the app.
for item in \
  "$CONTENTS/Frameworks/Sparkle.framework/Versions/B/XPCServices/Installer.xpc" \
  "$CONTENTS/Frameworks/Sparkle.framework/Versions/B/XPCServices/Downloader.xpc" \
  "$CONTENTS/Frameworks/Sparkle.framework/Versions/B/Autoupdate" \
  "$CONTENTS/Frameworks/Sparkle.framework/Versions/B/Updater.app" \
  "$CONTENTS/Frameworks/Sparkle.framework"; do
  [[ -e "$item" ]] && codesign "${SIGN_ARGS[@]}" "$item"
done
codesign "${SIGN_ARGS[@]}" "$APP"
codesign --verify --deep --strict "$APP"

echo "==> Done: $APP"
lipo -info "$CONTENTS/MacOS/ClipCap"
