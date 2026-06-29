#!/bin/bash
#
# build.sh — Compile and package Osmo Sync.app
#
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD="$DIR/build"
APP="$BUILD/Osmo Sync.app"
CONTENTS="$APP/Contents"

echo "==> Cleaning previous build"
rm -rf "$BUILD"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"

echo "==> Compiling (Swift)"
SOURCES=$(find "$DIR/Sources" -name '*.swift')
# shellcheck disable=SC2086
xcrun swiftc \
    -swift-version 5 \
    -O \
    -framework Cocoa \
    -framework SwiftUI \
    -framework Combine \
    -framework ServiceManagement \
    -o "$CONTENTS/MacOS/OsmoSync" \
    $SOURCES

cp "$DIR/Info.plist" "$CONTENTS/Info.plist"
printf 'APPL????' > "$CONTENTS/PkgInfo"

echo "==> Signing (ad-hoc)"
codesign --force --deep --sign - "$APP"

echo ""
echo "==> Done: $APP"
echo "    Run:        open \"$APP\""
echo "    CLI test:   \"$CONTENTS/MacOS/OsmoSync\" --sync-once"
echo "    Install:    cp -R \"$APP\" /Applications/"
