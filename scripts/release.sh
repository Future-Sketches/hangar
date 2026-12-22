#!/usr/bin/env bash
# Builds a release Hangar.app with embedded Sparkle.framework, signs it (Developer ID + Hardened
# Runtime + optional notarization/stapling when env vars are set, else ad-hoc), zips with ditto,
# EdDSA-signs the zip via Sparkle's sign_update reading from the macOS Keychain, writes/updates
# appcast.xml, and prints the SHA-256 digest for the Homebrew cask.
#
# This script NEVER publishes anything (no git push, no gh, no uploads).
#
# Usage:
#   scripts/release.sh VERSION [options]
#
# Options:
#   --dry-run                Run the full build/embed/sign/zip/appcast flow without mutating
#                            Resources/Info.plist or touching the macOS Keychain / notarytool.
#   --build-number N         Explicit CFBundleVersion integer (default: current + 1).
#   --notes-file PATH        Optional HTML release notes file for appcast <description>.
#   --appcast PATH           Path to write/update appcast.xml (default: <out-dir>/appcast.xml).
#   --out-dir DIR            Output directory (default: build/release).
#   --plist PATH             Info.plist to read/bump (default: Resources/Info.plist).
#   --sign-update PATH       Path to Sparkle's sign_update binary (default: auto-detected).
#
# Environment variables:
#   HANGAR_SIGN_IDENTITY     Developer ID Application identity. When unset, signs ad-hoc ("-").
#   HANGAR_NOTARY_PROFILE    notarytool keychain profile. Requires HANGAR_SIGN_IDENTITY.
#   SPARKLE_KEYCHAIN_ACCOUNT Optional Sparkle Keychain account name passed to sign_update.
#   SPARKLE_ED_KEY_FILE      Optional file with the EdDSA private key (instead of the Keychain).
#   SPARKLE_SIGN_UPDATE      Optional fallback path to Sparkle's sign_update binary.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

usage() {
    sed -n '2,27p' "$0" | sed 's/^# \{0,1\}//'
}

if [ $# -lt 1 ]; then
    usage >&2
    exit 2
fi

VERSION=""
DRY_RUN=0
BUILD_NUMBER=""
NOTES_FILE=""
APPCAST_PATH=""
OUT_DIR="$ROOT/build/release"
PLIST_PATH="$ROOT/Resources/Info.plist"
SIGN_UPDATE_BIN="${SPARKLE_SIGN_UPDATE:-}"
ENTITLEMENTS="$ROOT/Resources/Hangar.entitlements"

while [ $# -gt 0 ]; do
    case "$1" in
        -h|--help)
            usage
            exit 0
            ;;
        --dry-run)
            DRY_RUN=1
            shift
            ;;
        --build-number)
            [ $# -ge 2 ] || { echo "error: --build-number requires a value" >&2; exit 2; }
            BUILD_NUMBER="$2"
            shift 2
            ;;
        --notes-file)
            [ $# -ge 2 ] || { echo "error: --notes-file requires a value" >&2; exit 2; }
            NOTES_FILE="$2"
            shift 2
            ;;
        --appcast)
            [ $# -ge 2 ] || { echo "error: --appcast requires a value" >&2; exit 2; }
            APPCAST_PATH="$2"
            shift 2
            ;;
        --out-dir)
            [ $# -ge 2 ] || { echo "error: --out-dir requires a value" >&2; exit 2; }
            OUT_DIR="$2"
            shift 2
            ;;
        --plist)
            [ $# -ge 2 ] || { echo "error: --plist requires a value" >&2; exit 2; }
            PLIST_PATH="$2"
            shift 2
            ;;
        --sign-update)
            [ $# -ge 2 ] || { echo "error: --sign-update requires a value" >&2; exit 2; }
            SIGN_UPDATE_BIN="$2"
            shift 2
            ;;
        --*)
            echo "error: unknown option: $1" >&2
            exit 2
            ;;
        *)
            if [ -z "$VERSION" ]; then
                VERSION="$1"
                shift
            else
                echo "error: unexpected positional argument: $1" >&2
                exit 2
            fi
            ;;
    esac
done

[ -n "$VERSION" ] || { echo "error: VERSION is required (e.g. 0.2.0)" >&2; exit 2; }
[ -f "$PLIST_PATH" ] || { echo "error: Info.plist not found at $PLIST_PATH" >&2; exit 1; }
[ -f "$ENTITLEMENTS" ] || { echo "error: entitlements not found at $ENTITLEMENTS" >&2; exit 1; }

if [ -n "${HANGAR_NOTARY_PROFILE:-}" ] && [ -z "${HANGAR_SIGN_IDENTITY:-}" ]; then
    echo "error: HANGAR_NOTARY_PROFILE requires HANGAR_SIGN_IDENTITY to be set" >&2
    exit 1
fi

mkdir -p "$OUT_DIR"
APPCAST_PATH="${APPCAST_PATH:-$OUT_DIR/appcast.xml}"

echo "==> Building ReleaseHelper and Hangar (release)"
swift build -c release --product ReleaseHelper
swift build -c release --product Hangar
BIN_DIR="$(swift build -c release --show-bin-path)"
RELEASE_HELPER="$BIN_DIR/ReleaseHelper"
HANGAR_BIN="$BIN_DIR/Hangar"

[ -x "$RELEASE_HELPER" ] || { echo "error: ReleaseHelper binary missing at $RELEASE_HELPER" >&2; exit 1; }
[ -x "$HANGAR_BIN" ] || { echo "error: Hangar binary missing at $HANGAR_BIN" >&2; exit 1; }

TARGET_PLIST="$PLIST_PATH"
if [ "$DRY_RUN" -eq 1 ]; then
    TARGET_PLIST="$OUT_DIR/Info.plist.dry-run"
    cp "$PLIST_PATH" "$TARGET_PLIST"
fi

echo "==> Bumping version to $VERSION"
BUMP_ARGS=(bump-plist --plist "$TARGET_PLIST" --version "$VERSION")
if [ -n "$BUILD_NUMBER" ]; then
    BUMP_ARGS+=(--build "$BUILD_NUMBER")
fi

BUMP_OUTPUT="$("$RELEASE_HELPER" "${BUMP_ARGS[@]}")"
SHORT_VERSION="$(printf '%s\n' "$BUMP_OUTPUT" | awk -F= '$1=="SHORT_VERSION"{print $2}')"
BUILD_VERSION="$(printf '%s\n' "$BUMP_OUTPUT" | awk -F= '$1=="BUILD_VERSION"{print $2}')"
plutil -lint "$TARGET_PLIST" >/dev/null
echo "    CFBundleShortVersionString=$SHORT_VERSION  CFBundleVersion=$BUILD_VERSION"

MIN_SYS_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$TARGET_PLIST" 2>/dev/null || echo "14.0")"

SPARKLE_FRAMEWORK="$(find "$ROOT/.build/artifacts" -path '*/Sparkle.xcframework/macos-*/Sparkle.framework' -type d | head -n 1)"
if [ -z "$SPARKLE_FRAMEWORK" ] || [ ! -d "$SPARKLE_FRAMEWORK" ]; then
    echo "error: Sparkle.framework not found under .build/artifacts (run swift package resolve)" >&2
    exit 1
fi

APP="$OUT_DIR/Hangar.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"

cp "$HANGAR_BIN" "$APP/Contents/MacOS/Hangar"
cp "$TARGET_PLIST" "$APP/Contents/Info.plist"

echo "==> Embedding Sparkle.framework and configuring @executable_path/../Frameworks rpath"
ditto "$SPARKLE_FRAMEWORK" "$APP/Contents/Frameworks/Sparkle.framework"

if ! otool -l "$APP/Contents/MacOS/Hangar" | grep -Fq "@executable_path/../Frameworks"; then
    install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP/Contents/MacOS/Hangar"
fi

sign_item() {
    local target="$1"
    shift
    if [ -n "${HANGAR_SIGN_IDENTITY:-}" ]; then
        codesign --force --options runtime --timestamp "$@" --sign "$HANGAR_SIGN_IDENTITY" "$target"
    else
        codesign --force "$@" --sign - "$target"
    fi
}

SPARKLE_V="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"

if [ -n "${HANGAR_SIGN_IDENTITY:-}" ]; then
    echo "==> Signing inside-out with Developer ID: $HANGAR_SIGN_IDENTITY"
else
    echo "==> Signing inside-out (ad-hoc; set HANGAR_SIGN_IDENTITY for Developer ID)"
fi

if [ -d "$SPARKLE_V/XPCServices/Installer.xpc" ]; then
    sign_item "$SPARKLE_V/XPCServices/Installer.xpc" --preserve-metadata=entitlements
fi
if [ -d "$SPARKLE_V/XPCServices/Downloader.xpc" ]; then
    sign_item "$SPARKLE_V/XPCServices/Downloader.xpc" --preserve-metadata=entitlements
fi
if [ -f "$SPARKLE_V/Autoupdate" ]; then
    sign_item "$SPARKLE_V/Autoupdate"
fi
if [ -d "$SPARKLE_V/Updater.app" ]; then
    sign_item "$SPARKLE_V/Updater.app"
fi
sign_item "$APP/Contents/Frameworks/Sparkle.framework"

if [ -n "${HANGAR_SIGN_IDENTITY:-}" ]; then
    sign_item "$APP" --entitlements "$ENTITLEMENTS"
else
    sign_item "$APP"
fi

echo "==> Verifying code signature"
codesign --verify --deep --strict --verbose=2 "$APP"

if [ -n "${HANGAR_SIGN_IDENTITY:-}" ] && [ -n "${HANGAR_NOTARY_PROFILE:-}" ]; then
    if [ "$DRY_RUN" -eq 1 ]; then
        echo "==> Dry-run: skipping notarytool submit and stapler staple"
    else
        NOTARY_ZIP="$OUT_DIR/Hangar-$SHORT_VERSION-notary.zip"
        rm -f "$NOTARY_ZIP"
        echo "==> Submitting to Apple notarization (profile: $HANGAR_NOTARY_PROFILE)"
        ditto -c -k --keepParent "$APP" "$NOTARY_ZIP"
        xcrun notarytool submit "$NOTARY_ZIP" --keychain-profile "$HANGAR_NOTARY_PROFILE" --wait
        rm -f "$NOTARY_ZIP"
        echo "==> Stapling notarization ticket to $APP"
        xcrun stapler staple "$APP"
        xcrun stapler validate "$APP"
    fi
fi

ZIP_PATH="$OUT_DIR/Hangar-$SHORT_VERSION.zip"
rm -f "$ZIP_PATH"
echo "==> Archiving $ZIP_PATH with ditto"
ditto -c -k --keepParent "$APP" "$ZIP_PATH"

ZIP_LENGTH="$(stat -f%z "$ZIP_PATH")"
ZIP_SHA256="$(shasum -a 256 "$ZIP_PATH" | awk '{print $1}')"

if [ "$DRY_RUN" -eq 1 ]; then
    echo "==> Dry-run: skipping Sparkle sign_update keychain lookup"
    ED_SIG="DRY_RUN_SIGNATURE_NOT_FOR_DISTRIBUTION"
else
    if [ -z "$SIGN_UPDATE_BIN" ]; then
        SIGN_UPDATE_BIN="$(find "$ROOT/.build/artifacts" -path '*/Sparkle/bin/sign_update' -type f | head -n 1)"
    fi
    if [ -z "$SIGN_UPDATE_BIN" ] || [ ! -x "$SIGN_UPDATE_BIN" ]; then
        echo "error: Sparkle sign_update tool not found; pass --sign-update or set SPARKLE_SIGN_UPDATE" >&2
        exit 1
    fi

    SIGN_ARGS=(-p)
    if [ -n "${SPARKLE_KEYCHAIN_ACCOUNT:-}" ]; then
        SIGN_ARGS+=(--account "$SPARKLE_KEYCHAIN_ACCOUNT")
    fi
    if [ -n "${SPARKLE_ED_KEY_FILE:-}" ]; then
        SIGN_ARGS+=(--ed-key-file "$SPARKLE_ED_KEY_FILE")
    fi

    echo "==> Signing archive with Sparkle sign_update (reading EdDSA key from macOS Keychain)"
    if ! ED_SIG="$("$SIGN_UPDATE_BIN" "${SIGN_ARGS[@]}" "$ZIP_PATH")"; then
        echo "error: sign_update failed. Ensure you ran Sparkle's generate_keys once so the EdDSA private key exists in your macOS Keychain." >&2
        exit 1
    fi
    ED_SIG="$(printf '%s' "$ED_SIG" | tr -d '\r\n')"
    [ -n "$ED_SIG" ] || { echo "error: sign_update returned an empty signature" >&2; exit 1; }
fi

echo "==> Updating appcast: $APPCAST_PATH"
APPCAST_ARGS=(
    upsert-appcast
    --appcast "$APPCAST_PATH"
    --short-version "$SHORT_VERSION"
    --build-version "$BUILD_VERSION"
    --min-system-version "$MIN_SYS_VERSION"
    --ed-signature "$ED_SIG"
    --length "$ZIP_LENGTH"
)
if [ -n "$NOTES_FILE" ]; then
    APPCAST_ARGS+=(--notes-file "$NOTES_FILE")
fi
"$RELEASE_HELPER" "${APPCAST_ARGS[@]}"

if command -v xmllint >/dev/null 2>&1; then
    xmllint --noout "$APPCAST_PATH"
fi

echo ""
echo "Release build ready (nothing was pushed or published):"
echo "  Version:   $SHORT_VERSION (build $BUILD_VERSION)"
echo "  Signing:   ${HANGAR_SIGN_IDENTITY:-ad-hoc (-)}"
if [ -n "${HANGAR_SIGN_IDENTITY:-}" ] && [ -n "${HANGAR_NOTARY_PROFILE:-}" ] && [ "$DRY_RUN" -eq 0 ]; then
    echo "  Notarized: yes (stapled)"
else
    echo "  Notarized: no"
fi
echo "  App:       $APP"
echo "  Archive:   $ZIP_PATH ($ZIP_LENGTH bytes)"
echo "  Appcast:   $APPCAST_PATH"
echo "  SHA-256:   $ZIP_SHA256"
if [ "$DRY_RUN" -eq 1 ]; then
    echo "  Note:      DRY RUN — Info.plist was not modified and appcast has a placeholder signature."
fi
