#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
check=MemoryCheck
for flag in "$@"; do
    case "$flag" in
        --topics) check=TopicCheck ;;
        --tabs) check=TabCheck ;;
        --switching) check=ToolSwitchCheck ;;
        --render) export NOTCHDOCK_RENDER=1 ;;
        *) echo "Usage: $0 [--topics|--tabs|--switching] [--render]" >&2; exit 2 ;;
    esac
done
exec bash script/check_all.sh "$check"
