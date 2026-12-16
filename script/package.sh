#!/bin/bash
# Make a fresh ZIP and verify its contents independently of the build folder.
# No files or credentials are sent to a notary service by this script.
set -euo pipefail
cd "$(dirname "$0")/.."

mode="${1:---distribution}"
case "$mode" in
    --local) unset NOTCHDOCK_SIGN_IDENTITY ;;
    --distribution)
        if [[ "${NOTCHDOCK_SIGN_IDENTITY:-}" != "Developer ID Application: "* ]]; then
            echo "Set NOTCHDOCK_SIGN_IDENTITY to a Developer ID Application certificate, or use --local for testing." >&2
            exit 1
        fi ;;
    *) echo "Usage: $0 [--local|--distribution]" >&2; exit 2 ;;
esac
work="$(mktemp -d "${TMPDIR:-$PWD/.build}/NotchDock-package.XXXXXX")"
NOTCHDOCK_OUTPUT_DIR="$work" ./build.sh
app="$work/NotchDock.app"
if [[ "$mode" == --distribution ]]; then
    info="$(codesign -dv --verbose=4 "$app" 2>&1)"
    grep -q '^Authority=Developer ID Application:' <<<"$info"
    grep -Eq 'flags=.*runtime' <<<"$info"
    grep -q '^Timestamp=' <<<"$info"
fi
mkdir -p build/packages
variant=system
if [[ -d "$app/Contents/Resources/British Voices" ]]; then variant=neural; fi
folder="$(mktemp -d "$PWD/build/packages/NotchDock-$variant.XXXXXX")"
file="$folder/NotchDock.zip"
ditto -c -k --norsrc --noextattr --keepParent "$app" "$file"
ditto -x -k "$file" "$work/unpacked"
unpacked="$work/unpacked/NotchDock.app"
codesign --verify --deep --strict --verbose=2 "$unpacked"
plutil -lint "$unpacked/Contents/Info.plist"
cmp "$app/Contents/MacOS/NotchDock" "$unpacked/Contents/MacOS/NotchDock"
shasum -a 256 "$file"
if [[ "$mode" == --local ]]; then
    echo "Local test archive only. The app is ad-hoc signed."
else
    echo "This archive still needs notarization and a Gatekeeper check before release."
fi
