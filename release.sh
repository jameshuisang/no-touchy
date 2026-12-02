#!/bin/bash
# Builds dist/NoTouchy-<version>.dmg: signed with Developer ID, notarized by Apple
# and stapled, so it opens on any Mac without a Gatekeeper warning.
#
# One-time setup, which stores an app-specific password in your keychain:
#   xcrun notarytool store-credentials notouchy-notary
# (create the password at https://account.apple.com → Sign-In and Security →
# App-Specific Passwords).
#
# Usage:
#   ./release.sh                 build, notarize, staple
#   ./release.sh --no-notarize   build the signed DMG only, to check it locally
#
# The version comes from CFBundleShortVersionString in Resources/Info.plist.
# Override the keychain profile with NOTARY_PROFILE, the certificate with
# CODESIGN_IDENTITY.
set -euo pipefail
cd "$(dirname "$0")"

NOTARIZE=1
[ "${1:-}" = "--no-notarize" ] && NOTARIZE=0
PROFILE="${NOTARY_PROFILE:-notouchy-notary}"

IDENTITY="${CODESIGN_IDENTITY:-}"
if [ -z "$IDENTITY" ]; then
    IDENTITY="$(security find-identity -v -p codesigning \
        | awk '/"Developer ID Application/ { print $2; exit }')"
fi
if [ -z "$IDENTITY" ]; then
    echo "No Developer ID Application certificate in the keychain." >&2
    echo "Create one at https://developer.apple.com/account/resources/certificates" >&2
    exit 1
fi

if [ "$NOTARIZE" = 1 ] && ! xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1; then
    echo "Can't reach Apple's notary service with the keychain profile \"$PROFILE\"." >&2
    echo "Store your credentials once, then run this again:" >&2
    echo "  xcrun notarytool store-credentials $PROFILE" >&2
    exit 1
fi

# Sends a file to Apple and waits for the verdict.
notarize() {
    local output id
    output="$(xcrun notarytool submit "$1" --keychain-profile "$PROFILE" --wait 2>&1 | tee /dev/stderr)"
    if ! grep -q "status: Accepted" <<<"$output"; then
        id="$(awk '/^ *id:/ { print $2; exit }' <<<"$output")"
        echo "Notarization failed for $1. Apple's reasons:" >&2
        echo "  xcrun notarytool log $id --keychain-profile $PROFILE" >&2
        exit 1
    fi
}

RELEASE=1 CODESIGN_IDENTITY="$IDENTITY" ./build.sh

APP="build/NoTouchy.app"
VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")"
DMG="dist/NoTouchy-$VERSION.dmg"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

codesign --verify --strict --deep "$APP"

# The app is notarized and stapled on its own first, so it still opens offline once
# it has been dragged out of the disk image.
if [ "$NOTARIZE" = 1 ]; then
    ditto -c -k --keepParent "$APP" "$WORK/NoTouchy.zip"
    notarize "$WORK/NoTouchy.zip"
    xcrun stapler staple "$APP"
fi

mkdir -p dist "$WORK/NoTouchy"
ditto "$APP" "$WORK/NoTouchy/NoTouchy.app"
ln -s /Applications "$WORK/NoTouchy/Applications"
rm -f "$DMG"
hdiutil create -quiet -volname "NoTouchy" -srcfolder "$WORK/NoTouchy" -format UDZO "$DMG"
codesign --force --timestamp --sign "$IDENTITY" "$DMG"

if [ "$NOTARIZE" = 1 ]; then
    notarize "$DMG"
    xcrun stapler staple "$DMG"
    spctl --assess --type open --context context:primary-signature --verbose "$DMG"
    echo "Released $DMG (notarized and stapled)"
else
    echo "Built $DMG (signed, NOT notarized: other Macs will refuse to open it)"
fi
