#!/bin/sh
set -eu

# Desktop sync can reattach FinderInfo between signing and verification.
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
app="$stage/AI Usage.app"
bin="${AI_USAGE_BIN:-.build/release/AIUsage}"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" dist
cp -X "$bin" "$app/Contents/MacOS/AIUsage"
cp -X Resources/Info.plist "$app/Contents/"
swiftc -warnings-as-errors -framework AppKit scripts/icon.swift -o "$stage/draw-icon"
"$stage/draw-icon" "$app/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
ditto -c -k --norsrc --keepParent "$app" "$stage/AI Usage.zip"
mv -f "$stage/AI Usage.zip" dist/
