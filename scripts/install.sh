#!/bin/sh
# Install a verified Apple Silicon release. Keep the old app until the new
# bundle has passed all checks and can be moved into place on the same volume.
set -eu

fail() {
    printf 'Clearance: %s\n' "$1" >&2
    exit 1
}

download() {
    curl -fsSL --proto '=https' --retry 2 -o "$2" "$1"
}

resolve_latest() {
    url=$(curl -fsSLI --proto '=https' --retry 2 -o /dev/null -w '%{url_effective}' \
        https://github.com/AMohamed0/clearance/releases/latest)
    case "$url" in
        https://github.com/AMohamed0/clearance/releases/tag/v*)
            printf '%s\n' "${url##*/}"
            ;;
        *)
            fail "Could not resolve the latest release."
            ;;
    esac
}

is_clearance() {
    [ ! -L "$1" ] &&
        [ -d "$1" ] &&
        [ "$(plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist" 2>/dev/null || true)" = local.clearance.menubar ]
}

matches_release() {
    [ -x "$1/Contents/MacOS/Clearance" ] &&
        [ "$(plutil -extract CFBundleShortVersionString raw "$1/Contents/Info.plist" 2>/dev/null || true)" = "$version" ] &&
        codesign --verify --strict "$1" 2>/dev/null
}

cleanup() {
    if [ -d "$stage/previous" ] && [ ! -e "$app" ]; then
        mv "$stage/previous" "$app" || fail "Previous app saved at $stage/previous"
    fi
    rm -rf "${stage:?}"
}

install_clearance() {
    [ "$(uname -s)" = Darwin ] && [ "$(uname -m)" = arm64 ] ||
        fail "Requires macOS on Apple Silicon."

    dir=${CLEARANCE_INSTALL_DIR:-$HOME/Applications}
    case "$dir" in
        /*) ;;
        *) dir=$PWD/$dir ;;
    esac
    mkdir -p "$dir"
    app=$dir/Clearance.app
    stage=$(mktemp -d "$dir/.clearance.XXXXXXXX")
    trap cleanup EXIT
    trap 'exit 1' HUP INT TERM
    cd "$stage"

    tag=${CLEARANCE_VERSION:-}
    if [ -z "$tag" ]; then
        tag=$(resolve_latest)
    fi
    version=${tag#v}
    case "$version" in
        *[!0-9.]*) fail "Expected a version like 1.0.2 or v1.0.2." ;;
    esac
    printf '%s\n' "$version" | grep -Eq '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$' ||
        fail "Expected a version like 1.0.2 or v1.0.2."
    tag=v$version

    if [ -e "$app" ] || [ -L "$app" ]; then
        is_clearance "$app" || fail "Refusing to replace an unrelated app or symlink at $app."
        if matches_release "$app"; then
            printf 'Clearance %s is already installed at %s\n' "$tag" "$app"
            return
        fi
    fi

    archive=Clearance-$version.zip
    base=https://github.com/AMohamed0/clearance/releases/download/$tag
    download "$base/$archive" "$archive" || fail "No archive available for $tag. Check the release or build from source."
    download "$base/$archive.sha256" "$archive.sha256" || fail "Missing checksum for $tag."
    # Only check this archive, never other paths supplied by the checksum file.
    awk -v file="$archive" '
        NF == 2 && $2 == file && length($1) == 64 && $1 ~ /^[[:xdigit:]]+$/ {
            print $1 "  " file
            count++
        }
        END { if (count != 1) exit 1 }
    ' "$archive.sha256" > expected || fail "Missing or ambiguous checksum for $archive."
    shasum -a 256 -c expected
    ditto -x -k "$archive" unpacked
    if ! is_clearance unpacked/Clearance.app || ! matches_release unpacked/Clearance.app; then
        fail "The downloaded app did not pass validation."
    fi

    if [ -e "$app" ]; then
        mv "$app" "$stage/previous"
    fi
    mv unpacked/Clearance.app "$app"
    printf 'Installed Clearance %s at %s\n' "$tag" "$app"
}

install_clearance
