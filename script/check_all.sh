#!/bin/bash
# Standalone regression checks link the same module as the app without launching the drawer.
set -euo pipefail
cd "$(dirname "$0")/.."
unset NOTCHDOCK_SPEECH_LIBS
scratch="${TMPDIR:-$PWD/.build}/NotchDock-regression"
swift build --product NotchDock --scratch-path "$scratch"
d="$scratch/debug"
objects=()
for file in "$d"/NotchDock.build/*.swift.o; do
    if [[ "$file" != */NotchDockApp.swift.o ]]; then objects+=("$file"); fi
done
mkdir -p build
checks=(Tests/*Check.swift)
if [[ $# -gt 0 ]]; then
    checks=()
    for check in "$@"; do checks+=("Tests/$check.swift"); done
fi
for file in "${checks[@]}"; do
    name="$(basename "$file" .swift)"
    echo "Checking $name"
    # Older checks can also be compiled directly with a subset of source files.
    if ! grep -q '^@testable import NotchDock' "$file"; then
        { echo '@testable import NotchDock'; cat "$file"; } > "$scratch/$name.swift"
        file="$scratch/$name.swift"
    fi
    swiftc -swift-version 6 -parse-as-library -I "$d/Modules" "$file" "${objects[@]}" -o "$scratch/$name"
    if [[ "${NOTCHDOCK_RENDER:-0}" == 1 ]]; then
        "$scratch/$name" --render
    else
        "$scratch/$name"
    fi
done
