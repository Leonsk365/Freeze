#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
BUNDLE_ID="com.kiu.freeze"
APP_NAME="Freeze"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
SIGN_IDENTITY="${SIGN_IDENTITY:-Freeze Local Dev}"

echo "==> Building release binary with SDK: $SDKROOT"
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/$APP_NAME"
if [[ ! -f "$BIN_PATH" ]]; then
    echo "Error: compiled binary not found at $BIN_PATH" >&2
    exit 1
fi

echo "==> Generating AppIcon.icns"
mkdir -p "$BUILD_DIR"
swift "$ROOT_DIR/scripts/generate_icon.swift" "$BUILD_DIR/AppIcon.icns"

echo "==> Assembling $APP_BUNDLE"
rm -rf "$BUILD_DIR/LiteShot.app" "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
cp "$BUILD_DIR/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

# Sign with fixed local certificate if available, else ad-hoc with fixed identifier
if security find-identity -v -p codesigning | grep -q "\"$SIGN_IDENTITY\""; then
    echo "==> Signing with certificate: $SIGN_IDENTITY"
    codesign --force --deep --options runtime --sign "$SIGN_IDENTITY" --identifier "$BUNDLE_ID" "$APP_BUNDLE"
else
    echo "==> Signing ad-hoc with fixed identifier: $BUNDLE_ID"
    codesign --force --deep --sign - --identifier "$BUNDLE_ID" "$APP_BUNDLE"
    echo "    Tip: Create a self-signed Code Signing certificate named '$SIGN_IDENTITY' in Keychain Access"
    echo "    so macOS Screen Recording permission persists across future rebuilds."
fi

echo "==> Bundle built successfully:"
du -sh "$APP_BUNDLE"
