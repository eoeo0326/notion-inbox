#!/usr/bin/env bash
# 앱을 만들어 ~/Applications에 설치하고 실행한다. 이미 실행 중이면 종료한 뒤 바꾼다.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TARGET="$HOME/Applications/Notion Inbox.app"

"$ROOT/scripts/bundle.sh"
if pkill -x NotionInbox; then
    while pgrep -x NotionInbox > /dev/null; do sleep 0.2; done
fi
mkdir -p "$HOME/Applications"
rm -rf "$TARGET"
cp -R "$ROOT/build/Notion Inbox.app" "$TARGET"
open "$TARGET"
echo "installed: $TARGET"
