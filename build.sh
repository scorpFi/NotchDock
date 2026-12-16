#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
output="${NOTCHDOCK_OUTPUT_DIR:-$PWD/build}"
mkdir -p "$output"
output="$(cd "$output" && pwd)"
app="$output/NotchDock.app"
assets="${CLEAR_ENGLISH_ASSETS:-$PWD/../Clear English/.speech-assets}"
libs="$assets/sherpa-onnx-v1.13.3-osx-arm64-shared-lib/lib"
model="$assets/kokoro-multi-lang-v1_0"
voice="${NOTCHDOCK_VOICE:-auto}"
case "$voice" in
    auto|system|neural) ;;
    *) echo "NOTCHDOCK_VOICE must be auto, system or neural" >&2; exit 2 ;;
esac

if [[ -z "${CLEAR_ENGLISH_ASSETS:-}" && ! -d "$assets" ]]; then
    libs="/Applications/NotchDock.app/Contents/Frameworks"
    model="/Applications/NotchDock.app/Contents/Resources/British Voices"
fi
libraries=(libsherpa-onnx-c-api.dylib libonnxruntime.1.24.4.dylib)
files=(model.onnx voices.bin tokens.txt lexicon-gb-en.txt LICENSE)
pack_available() {
    [[ "$(uname -m)" == arm64 ]] || return 1
    local file
    for file in "${libraries[@]}"; do [[ -s "$libs/$file" ]] || return 1; done
    for file in "${files[@]}"; do [[ -s "$model/$file" ]] || return 1; done
    [[ -d "$model/espeak-ng-data" ]]
}
if [[ "$voice" == auto ]]; then
    if pack_available && sw_vers -productVersion | awk -F. '{exit !($1>15 || ($1==15 && $2>=5))}'; then
        voice=neural
    elif [[ -n "${CLEAR_ENGLISH_ASSETS:-}" ]]; then
        echo "The requested voice pack requires complete assets and Apple silicon running macOS 15.5 or later." >&2
        exit 1
    else
        voice=system
    fi
fi

unset NOTCHDOCK_SPEECH_LIBS
if [[ "$voice" == neural ]]; then
    pack_available || { echo "Incomplete British voice pack or unsupported architecture. Check CLEAR_ENGLISH_ASSETS." >&2; exit 1; }
    export NOTCHDOCK_SPEECH_LIBS="$libs"
fi

identity="${NOTCHDOCK_SIGN_IDENTITY:--}"
sign=(--force --sign "$identity")
if [[ "$identity" != "-" ]]; then
    [[ "$identity" == "Developer ID Application: "* ]] || { echo "Expected a Developer ID Application identity" >&2; exit 1; }
    sign+=(--timestamp --options runtime)
    plutil -lint Resources/NotchDock.entitlements
fi

echo "Building NotchDock with $voice speech..."
scratch="${TMPDIR:-$PWD/.build}/NotchDock-release-$voice"
swift build -c release --product NotchDock --scratch-path "$scratch"
# Sign outside synced folders. Finder metadata can invalidate strict signatures.
stage="$(mktemp -d "${TMPDIR:-$PWD/.build}/NotchDock-stage.XXXXXX")"
bundle="$stage/NotchDock.app"
contents="$bundle/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
cp "$scratch/release/NotchDock" "$contents/MacOS/"
cp Info.plist "$contents/"
if [[ -f Resources/AppIcon.icns ]]; then cp Resources/AppIcon.icns "$contents/Resources/"; fi

if [[ "$voice" == neural ]]; then
    plutil -replace LSMinimumSystemVersion -string 15.5 "$contents/Info.plist"
    mkdir -p "$contents/Frameworks" "$contents/Resources/British Voices"
    for file in "${libraries[@]}"; do
        cp "$libs/$file" "$contents/Frameworks/"
        codesign "${sign[@]}" "$contents/Frameworks/$file"
    done
    for file in "${files[@]}" espeak-ng-data; do cp -R "$model/$file" "$contents/Resources/British Voices/"; done
fi

plutil -lint "$contents/Info.plist"
xattr -cr "$bundle"
if [[ "$identity" != "-" ]]; then sign+=(--entitlements Resources/NotchDock.entitlements); fi
codesign "${sign[@]}" "$bundle"
codesign --verify --deep --strict "$bundle"

# Only replace the previous build once its successor is complete and verified.
if [[ -e "$app" ]]; then
    backup="$(mktemp -d "$output/previous.XXXXXX")"
    mv "$app" "$backup/"
    echo "Previous build preserved in $backup"
fi
mv "$bundle" "$app"
# A File Provider can attach FinderInfo as the bundle arrives on the Desktop.
xattr -d com.apple.FinderInfo "$app" 2>/dev/null || true
codesign --verify --deep --strict "$app"
if [[ "$identity" == "-" ]]; then
    echo "Local ad-hoc build ready at $app"
else
    echo "Signed build ready for notarization at $app"
fi
