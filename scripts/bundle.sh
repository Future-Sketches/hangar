#!/usr/bin/env bash
# Builds build/Hangar.app. No Xcode needed.
# Signing: a stable local identity keeps macOS permissions (Accessibility) across rebuilds; ad-hoc
# signatures change on every build and macOS then treats each build as a new app.
#   HANGAR_DEV_IDENTITY             identity name or SHA-1 (default: "Hangar Local Signing")
#   HANGAR_DEV_KEYCHAIN             optional: a dedicated keychain holding the identity
#   HANGAR_DEV_KEYCHAIN_PASS_FILE   optional: file with that keychain's password, used to unlock it
# If the identity isn't found it falls back to ad-hoc.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
BIN="$(swift build -c release --show-bin-path)/Hangar"
APP=build/Hangar.app
if [ -d "$APP" ]; then mv "$APP" "build/Hangar.app.old-$(date +%s)"; fi
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Hangar"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns Resources/MenuBarIcon.png Resources/MenuBarIcon@2x.png "$APP/Contents/Resources/"
ID="${HANGAR_DEV_IDENTITY:-Hangar Local Signing}"
KC="${HANGAR_DEV_KEYCHAIN:-}"
PASS_FILE="${HANGAR_DEV_KEYCHAIN_PASS_FILE:-}"
if [ -n "$KC" ]; then
    if [ -n "$PASS_FILE" ] && [ -f "$PASS_FILE" ]; then
        security unlock-keychain -p "$(cat "$PASS_FILE")" "$KC" 2>/dev/null || true
    fi
    KC_ARGS=(--keychain "$KC")
    FIND_ARGS=("$KC")
else
    KC_ARGS=()
    FIND_ARGS=()
fi
if security find-identity -p codesigning ${FIND_ARGS[@]+"${FIND_ARGS[@]}"} 2>/dev/null | grep -qF "$ID"; then
    codesign --force ${KC_ARGS[@]+"${KC_ARGS[@]}"} -s "$ID" "$APP"
else
    codesign --force -s - "$APP"
fi
echo "built $PWD/$APP"
