#!/usr/bin/env bash
# "build/Notion Inbox.app"을 만들고 ad-hoc 서명한다.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/Notion Inbox.app"
ASSETS="$ROOT/build/AppIcon.xcassets"
VERSION="$(tr -d '[:space:]' < "$ROOT/VERSION")"
BUILD="$(git -C "$ROOT" rev-list --count HEAD 2>/dev/null || echo 1)"

swift build --package-path "$ROOT" -c release --product NotionInbox
BIN="$(swift build --package-path "$ROOT" -c release --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/NotionInbox" "$APP/Contents/MacOS/"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" "$ROOT/Support/Info.plist" > "$APP/Contents/Info.plist"

if [ ! -d "$ASSETS" ] || [ "$ROOT/scripts/make-icon.swift" -nt "$ASSETS" ]; then
    rm -rf "$ASSETS"
    swift "$ROOT/scripts/make-icon.swift" "$ASSETS"
fi
xcrun actool "$ASSETS" --compile "$APP/Contents/Resources" --platform macosx --minimum-deployment-target 14.0 \
    --app-icon AppIcon --output-partial-info-plist "$ROOT/build/AppIcon.plist" > /dev/null

codesign --force --sign - "$APP"
echo "built: $APP ($VERSION, build $BUILD)"
