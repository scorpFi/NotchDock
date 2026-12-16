#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
contents="${1:-build/NotchDock.app}/Contents"
libs="$contents/Frameworks"
model="$contents/Resources/British Voices"
[[ -f "$model/model.onnx" ]] || { echo "Expected a neural voice build" >&2; exit 1; }
work="$(mktemp -d "${TMPDIR:-$PWD/.build}/NotchDock-voice.XXXXXX")"
clang -I Sources/CSpeechBridge/include -c Sources/CSpeechBridge/WordModel.c -o "$work/WordModel.o"
swiftc -swift-version 6 -parse-as-library -D NOTCHDOCK_NEURAL -I Sources/CSpeechBridge/include \
    Sources/NotchDock/NeuralSpeech.swift Sources/NotchDock/WordPronunciation.swift Tests/VoiceProbe.swift \
    "$work/WordModel.o" -L "$libs" -lsherpa-onnx-c-api "$libs/libonnxruntime.1.24.4.dylib" \
    -Xlinker -rpath -Xlinker "$libs" -o "$work/VoiceProbe"
"$work/VoiceProbe" "$model"
