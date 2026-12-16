#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode="${1:-run}"
case "$mode" in
    run|--verify|--debug|--logs|--telemetry) ;;
    *) echo "Usage: $0 [--verify|--debug|--logs|--telemetry]" >&2; exit 2 ;;
esac

./build.sh
app="${NOTCHDOCK_OUTPUT_DIR:-$PWD/build}/NotchDock.app"
codesign --verify --deep "$app"
if pgrep -x NotchDock >/dev/null; then
    osascript -e 'tell application id "com.adriandarda.NotchDock" to quit'
    for i in {1..50}; do
        pgrep -x NotchDock >/dev/null || break
        sleep 0.1
    done
    if pgrep -x NotchDock >/dev/null; then
        echo "NotchDock is still running." >&2
        exit 1
    fi
fi
if [[ "$mode" == --debug ]]; then
    exec lldb -- "$app/Contents/MacOS/NotchDock"
fi
open -n "$app"
case "$mode" in
    --verify) sleep 2; pgrep -x NotchDock ;;
    --logs) /usr/bin/log stream --style compact --predicate 'process == "NotchDock"' ;;
    --telemetry) /usr/bin/log stream --style compact --predicate 'subsystem == "com.adriandarda.NotchDock"' ;;
esac
