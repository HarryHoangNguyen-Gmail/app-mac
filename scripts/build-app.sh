#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

echo "→ Biên dịch"
swift build -c release

echo "→ Icon"
ICONSET="$(mktemp -d)/MarkShot.iconset"
mkdir -p "$ICONSET"
ICON_BIN="$(mktemp)"
swiftc -O -o "$ICON_BIN" "$ROOT/scripts/make-icon.swift" -framework AppKit
"$ICON_BIN" "$ICONSET"
rm -f "$ICON_BIN"

mkdir -p "$ROOT/dist"
iconutil -c icns "$ICONSET" -o "$ROOT/dist/MarkShot.icns"
rm -rf "$(dirname "$ICONSET")"

APP="$ROOT/dist/MarkShot.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$ROOT/.build/release/MarkShot" "$APP/Contents/MacOS/MarkShot"
cp "$ROOT/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/dist/MarkShot.icns" "$APP/Contents/Resources/MarkShot.icns"
chmod +x "$APP/Contents/MacOS/MarkShot"

codesign --force --sign - "$APP/Contents/MacOS/MarkShot"
codesign --force --sign - "$APP"

echo "→ Kiểm tra vẽ"
"$APP/Contents/MacOS/MarkShot" --self-test

echo "✓ $APP"
