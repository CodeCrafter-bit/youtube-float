#!/bin/zsh
set -eu
FLOAT_PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
FLOAT_APP_DIR="$FLOAT_PROJECT_DIR/YouTubeFloat.app"
mkdir -p "$FLOAT_APP_DIR/Contents/MacOS" "$FLOAT_APP_DIR/Contents/Resources"
cp "$FLOAT_PROJECT_DIR/source/Info.plist" "$FLOAT_APP_DIR/Contents/Info.plist"
cp "$FLOAT_PROJECT_DIR/source/AppIcon.icns" "$FLOAT_APP_DIR/Contents/Resources/AppIcon.icns"
swiftc -module-cache-path "$FLOAT_PROJECT_DIR/.module-cache" -target arm64-apple-macosx13.0 "$FLOAT_PROJECT_DIR/source/FloatPlayer.swift" -o "$FLOAT_APP_DIR/Contents/MacOS/YouTubeFloat"
codesign --force --sign - --identifier local.youtubefloat.desktop "$FLOAT_APP_DIR"
codesign --verify --deep --strict "$FLOAT_APP_DIR"
echo "Built: $FLOAT_APP_DIR"
