#!/bin/sh
# Check that the packaged archive is signed and carries VERSION, then write it to
# dist/release under its release name with a checksum beside it.
set -eu

version=${1:-}
case $version in
    '' | *[!0-9.]*) echo "Use a version such as 1.2.3." >&2; exit 1 ;;
esac

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
ditto -x -k "dist/AI Usage.zip" "$stage"
app="$stage/AI Usage.app"
codesign --verify --strict "$app"
for key in CFBundleShortVersionString CFBundleVersion; do
    found=$(plutil -extract "$key" raw "$app/Contents/Info.plist")
    if [ "$found" != "$version" ]; then
        echo "Expected $key=$version, found $found. Build with AI_USAGE_VERSION=$version." >&2
        exit 1
    fi
done

name="AI-Usage-$version.zip"
mkdir -p dist/release
rm -f dist/release/AI-Usage-*
cp "dist/AI Usage.zip" "dist/release/$name"
cd dist/release
shasum -a 256 "$name" > "$name.sha256"
shasum -a 256 -c "$name.sha256"
