#!/bin/sh
set -eu

# Desktop sync can reattach FinderInfo between signing and verification.
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
app="$stage/AI Usage.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" dist
cp -X .build/release/AIUsage "$app/Contents/MacOS/"
cp -X Resources/Info.plist "$app/Contents/"
swiftc -warnings-as-errors -framework AppKit scripts/icon.swift -o .build/draw-icon
.build/draw-icon "$app/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
ditto -c -k --norsrc --keepParent "$app" "$stage/AI Usage.zip"
mv "$stage/AI Usage.zip" dist/
