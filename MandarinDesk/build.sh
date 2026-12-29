#!/bin/bash
set -euo pipefail

APPNAME="Mandarin Desk"
BUNDLE_NAME="Mandarin Desk.app"
BINARY_NAME="MandarinDesk"
SRCDIR="Sources"
RESDIR="Resources"
BUILDDIR="build"
MODULE_CACHE="/tmp/MandarinDeskModuleCache"

echo "==> Cleaning build directory"
rm -rf "$BUILDDIR/$BUNDLE_NAME"
mkdir -p "$BUILDDIR/$BUNDLE_NAME/Contents/MacOS"
mkdir -p "$BUILDDIR/$BUNDLE_NAME/Contents/Resources"

echo "==> Compiling Swift sources"
swiftc \
    -target arm64-apple-macosx14.0 \
    -module-cache-path "$MODULE_CACHE" \
    -module-name MandarinDesk \
    -framework AppKit \
    -framework AVFoundation \
    -framework Speech \
    -O \
    "$SRCDIR"/*.swift \
    -o "$BUILDDIR/$BUNDLE_NAME/Contents/MacOS/$BINARY_NAME"

echo "==> Copying Info.plist"
cp Info.plist "$BUILDDIR/$BUNDLE_NAME/Contents/Info.plist"

echo "==> Copying resources"
if [ -d "$RESDIR" ] && [ "$(ls -A "$RESDIR")" ]; then
    cp -r "$RESDIR/"* "$BUILDDIR/$BUNDLE_NAME/Contents/Resources/"
fi

echo "==> Ad-hoc signing"
codesign --force --deep --sign - "$BUILDDIR/$BUNDLE_NAME"

echo ""
echo "Build complete: $BUILDDIR/$BUNDLE_NAME"
echo ""
echo "Run with:  open \"$BUILDDIR/$BUNDLE_NAME\""
