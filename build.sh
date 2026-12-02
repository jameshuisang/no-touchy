#!/bin/bash
# Builds build/NoTouchy.app.
#
# Signs with the "Developer ID Application" identity in the keychain when there is
# one, so everyday builds and released builds share a signature and the
# Accessibility grant survives both. Falls back to "Apple Development", then to
# ad-hoc signing, where the grant has to be given again after every build.
# Override with CODESIGN_IDENTITY.
#
# RELEASE=1 (set by release.sh) builds for Apple silicon and Intel and adds the
# secure timestamp that notarization requires.
set -euo pipefail
cd "$(dirname "$0")"

RELEASE="${RELEASE:-0}"
APP="build/NoTouchy.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

if [ "$RELEASE" = 1 ]; then
    # Each architecture is built on its own and set aside, because both builds can
    # land at the same path; lipo then joins them into one universal binary.
    SLICES="$(mktemp -d)"
    trap 'rm -rf "$SLICES"' EXIT
    for arch in arm64 x86_64; do
        triple="$arch-apple-macosx13.0"
        swift build -c release --product NoTouchy --triple "$triple"
        cp "$(swift build -c release --triple "$triple" --show-bin-path)/NoTouchy" "$SLICES/$arch"
    done
    lipo -create "$SLICES/arm64" "$SLICES/x86_64" -output "$APP/Contents/MacOS/NoTouchy"
else
    swift build -c release --product NoTouchy
    cp "$(swift build -c release --show-bin-path)/NoTouchy" "$APP/Contents/MacOS/NoTouchy"
fi

cp Resources/Info.plist "$APP/Contents/Info.plist"
# Regenerate with: swift scripts/make-icon.swift
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Optional built-in alarm video: drop a file you have the rights to ship at
# Resources/DefaultAlarm.mp4 (or .mov, .m4v). Without one, new users get the
# flash-and-beep alarm until they choose their own video.
for video in Resources/DefaultAlarm.*; do
    [ -e "$video" ] && cp "$video" "$APP/Contents/Resources/"
done

IDENTITY="${CODESIGN_IDENTITY:-}"
if [ -z "$IDENTITY" ]; then
    for kind in "Developer ID Application" "Apple Development"; do
        IDENTITY="$(security find-identity -v -p codesigning \
            | awk -v kind="\"$kind" 'index($0, kind) { print $2; exit }')"
        [ -n "$IDENTITY" ] && break
    done
fi

# The hardened runtime is required for notarization; everyday builds use it too so
# they behave like the released app. The secure timestamp needs Apple's server, so
# only release builds ask for it.
if [ "$RELEASE" = 1 ]; then TIMESTAMP="--timestamp"; else TIMESTAMP="--timestamp=none"; fi
codesign --force --options runtime "$TIMESTAMP" --sign "${IDENTITY:--}" "$APP"

echo "Built $APP (signed with ${IDENTITY:-ad-hoc})"
