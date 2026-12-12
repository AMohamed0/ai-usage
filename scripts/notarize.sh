#!/bin/sh
# Only the main-branch release job receives these credentials.
set -eu
: "${DEVELOPER_ID_P12_BASE64:?Missing Developer ID Application certificate}"
: "${DEVELOPER_ID_PASSWORD:?Missing certificate password}"
: "${ASC_KEY_BASE64:?Missing App Store Connect team key}"
: "${ASC_KEY_ID:?Missing key ID}"
: "${ASC_ISSUER_ID:?Missing issuer ID}"

umask 077
stage=$(mktemp -d)
keychain="$stage/signing.keychain-db"
cleanup() {
    security delete-keychain "$keychain" >/dev/null 2>&1 || true
    rm -rf "$stage"
}
trap cleanup EXIT

# Sign the tested executable without rebuilding or running it with secrets.
ditto -x -k "dist/Clearance.zip" "$stage"
app="$stage/Clearance.app"
codesign --verify --strict "$app"
password=$(openssl rand -hex 32)
security create-keychain -p "$password" "$keychain"
security unlock-keychain -p "$password" "$keychain"
printf '%s' "$DEVELOPER_ID_P12_BASE64" | base64 -D > "$stage/identity.p12"
security import "$stage/identity.p12" -k "$keychain" -P "$DEVELOPER_ID_PASSWORD" -T /usr/bin/codesign
security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain" >/dev/null
codesign --force --options runtime --timestamp --keychain "$keychain" --sign "Developer ID Application" "$app"
codesign --verify --strict "$app"

printf '%s' "$ASC_KEY_BASE64" | base64 -D > "$stage/key.p8"
ditto -c -k --keepParent "$app" "$stage/submit.zip"
xcrun notarytool submit "$stage/submit.zip" --key "$stage/key.p8" --key-id "$ASC_KEY_ID" \
    --issuer "$ASC_ISSUER_ID" --wait --timeout 15m
xcrun stapler staple "$app"
xcrun stapler validate "$app"
ditto -c -k --keepParent "$app" "$stage/signed.zip"
mv -f "$stage/signed.zip" "dist/Clearance.zip"
