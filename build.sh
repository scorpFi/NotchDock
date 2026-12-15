#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="NotchDock"
SCRATCH_DIR="/tmp/NotchDock-build"
BUILD_DIR="$SCRATCH_DIR/release"
APP_BUNDLE="$PROJECT_DIR/build/${APP_NAME}.app"

SPEECH_ASSETS="${CLEAR_ENGLISH_ASSETS:-$PROJECT_DIR/../Clear English/.speech-assets}"
SPEECH_LIBS="$SPEECH_ASSETS/sherpa-onnx-v1.13.3-osx-arm64-shared-lib/lib"
SPEECH_MODEL="$SPEECH_ASSETS/kokoro-multi-lang-v1_0"

# Reuse the installed voice pack when the sibling project has moved.
if [ -z "${CLEAR_ENGLISH_ASSETS:-}" ] && [ ! -d "$SPEECH_ASSETS" ] && [ -d "/Applications/NotchDock.app" ]; then
    SPEECH_LIBS="/Applications/NotchDock.app/Contents/Frameworks"
    SPEECH_MODEL="/Applications/NotchDock.app/Contents/Resources/British Voices"
fi
export NOTCHDOCK_SPEECH_LIBS="$SPEECH_LIBS"

if [ ! -f "$SPEECH_LIBS/libsherpa-onnx-c-api.dylib" ] || [ ! -f "$SPEECH_LIBS/libonnxruntime.1.24.4.dylib" ] || [ ! -f "$SPEECH_MODEL/model.onnx" ]; then
    echo "Error: Clear English speech assets not found at: $SPEECH_ASSETS" >&2
    exit 1
fi

echo "Building ${APP_NAME} (release)..."
cd "$PROJECT_DIR"
swift build -c release --scratch-path "$SCRATCH_DIR"

echo "Assembling ${APP_BUNDLE}..."
if [ -e "$APP_BUNDLE" ]; then
    backup="$(mktemp -d "$PROJECT_DIR/build/previous.XXXXXX")"
    mv "$APP_BUNDLE" "$backup/$APP_NAME.app"
    echo "Previous build preserved in $backup"
fi
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources/British Voices"
mkdir -p "$APP_BUNDLE/Contents/Frameworks"

cp "$BUILD_DIR/$APP_NAME" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp "$PROJECT_DIR/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
if [ -f "$PROJECT_DIR/Resources/AppIcon.icns" ]; then
    cp "$PROJECT_DIR/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
fi

echo "Bundling speech runtime and British voice assets..."
cp "$SPEECH_LIBS/libsherpa-onnx-c-api.dylib" "$SPEECH_LIBS/libonnxruntime.1.24.4.dylib" "$APP_BUNDLE/Contents/Frameworks/"
cp "$SPEECH_MODEL/model.onnx" \
   "$SPEECH_MODEL/voices.bin" \
   "$SPEECH_MODEL/tokens.txt" \
   "$SPEECH_MODEL/lexicon-gb-en.txt" \
   "$SPEECH_MODEL/LICENSE" \
   "$APP_BUNDLE/Contents/Resources/British Voices/"
cp -R "$SPEECH_MODEL/espeak-ng-data" "$APP_BUNDLE/Contents/Resources/British Voices/"

echo "Code signing ${APP_BUNDLE} (ad-hoc)..."
for lib in "$APP_BUNDLE/Contents/Frameworks/libsherpa-onnx-c-api.dylib" \
           "$APP_BUNDLE/Contents/Frameworks/libonnxruntime.1.24.4.dylib"; do
    codesign --force --sign - "$lib"
done

signed=false
for attempt in 1 2 3 4 5; do
    xattr -cr "$APP_BUNDLE"
    if codesign --force --deep --sign - "$APP_BUNDLE" 2>/dev/null; then
        signed=true
        break
    fi
    sleep 0.5
done
if [ "$signed" != true ]; then
    xattr -cr "$APP_BUNDLE"
    codesign --force --deep --sign - "$APP_BUNDLE"
fi

echo "Done! App bundle ready at: $APP_BUNDLE"
