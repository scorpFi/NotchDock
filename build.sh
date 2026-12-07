#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="NotchDock"
SCRATCH_DIR="/tmp/NotchDock-build"
BUILD_DIR="$SCRATCH_DIR/release"
APP_BUNDLE="$PROJECT_DIR/build/${APP_NAME}.app"

echo "Building ${APP_NAME} (release)..."
cd "$PROJECT_DIR"
swift build -c release --scratch-path "$SCRATCH_DIR"

echo "Assembling ${APP_BUNDLE}..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

cp "$BUILD_DIR/$APP_NAME" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp "$PROJECT_DIR/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
if [ -f "$PROJECT_DIR/Resources/AppIcon.icns" ]; then
    cp "$PROJECT_DIR/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
fi

echo "Code signing ${APP_BUNDLE} (ad-hoc)..."
xattr -cr "$APP_BUNDLE"
codesign --force --deep --sign - "$APP_BUNDLE"

echo "Done! App bundle ready at: $APP_BUNDLE"
