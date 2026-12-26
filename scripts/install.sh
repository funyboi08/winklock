#!/bin/bash
# Installs or updates Winklock from the latest GitHub release.
#
#   curl -fsSL https://raw.githubusercontent.com/funyboi08/winklock/main/scripts/install.sh | bash
#
# It downloads the disk image, checks it, and copies Winklock to the Applications folder.
# It does not ask for your password and changes nothing else.
# Set WINKLOCK_DIR to install into another folder.
set -euo pipefail

fail() { echo "Winklock was not installed: $1" >&2; exit 1; }

# Everything is inside a function, so a download that stops halfway runs nothing.
main() {
    local from=https://github.com/funyboi08/winklock/releases/latest/download
    local to=${WINKLOCK_DIR:-/Applications} app

    [ "$(uname -s)" = Darwin ] || fail "it only works on a Mac."
    [ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" = 1 ] || fail "it needs a MacBook with Apple silicon."
    [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 14 ] || fail "it needs macOS 14 or later."
    [ -d "$to" ] && [ -w "$to" ] || fail "this account cannot write to $to."
    app=$to/Winklock.app
    if pgrep -f "^$app/Contents/MacOS/Winklock" >/dev/null; then
        fail "it is running. Click the Winklock icon in the menu bar, choose Quit, and run this again."
    fi

    work=$(mktemp -d)
    trap 'hdiutil detach -quiet "$work/disk" 2>/dev/null || true; rm -rf "$work"' EXIT

    echo "Downloading Winklock..."
    curl -fsSL --proto '=https' --proto-redir '=https' -o "$work/Winklock.dmg" "$from/Winklock.dmg" || fail "the download failed."
    curl -fsSL --proto '=https' --proto-redir '=https' -o "$work/Winklock.dmg.sha256" "$from/Winklock.dmg.sha256" || fail "the download failed."

    echo "Checking it..."
    (cd "$work" && shasum -a 256 -c Winklock.dmg.sha256 >/dev/null 2>&1) || fail "the download is damaged. Please try again."
    hdiutil attach -quiet -nobrowse -readonly -mountpoint "$work/disk" "$work/Winklock.dmg" || fail "the disk image does not open."
    codesign --verify --strict "$work/disk/Winklock.app" 2>/dev/null || fail "the app is damaged. Please try again."

    # The old version is replaced only after the new one is completely copied.
    rm -rf "$to/.Winklock.new"
    ditto "$work/disk/Winklock.app" "$to/.Winklock.new"
    rm -rf "$app"
    mv "$to/.Winklock.new" "$app"

    echo "Winklock is in $to."
    [ -n "${WINKLOCK_DIR:-}" ] || open "$app"
    echo "Look for its window to set up your face and password."
}

main
