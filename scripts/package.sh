#!/bin/bash
# Builds a Release Rekey.app and packs it for distribution:
#   build/dist/Rekey-<version>.zip   (ditto, keeps the signature and symlinks)
#   build/dist/Rekey-<version>.dmg   (the app + an /Applications symlink; no Finder window layout)
# <version> is MARKETING_VERSION from project.yml. Opens no windows.
# Usage: scripts/package.sh
set -euo pipefail
source "$(dirname "$0")/common.sh"

VERSION="$(sed -nE 's/^[[:space:]]*MARKETING_VERSION:[[:space:]]*"?([^"[:space:]]+)"?.*/\1/p' project.yml | head -1)"
[ -n "$VERSION" ] || { echo "error: MARKETING_VERSION not found in project.yml" >&2; exit 1; }

# build.sh verifies the signature and prints the .app path as its last line.
APP="$("$ROOT/scripts/build.sh" Release | tail -1)"
[ -d "$APP" ] || { echo "error: build did not produce $APP" >&2; exit 1; }
codesign --verify --deep --strict "$APP"

DIST="$ROOT/build/dist"
ZIP="$DIST/Rekey-$VERSION.zip"
DMG="$DIST/Rekey-$VERSION.dmg"
rm -rf "$DIST"
mkdir -p "$DIST"

ditto -c -k --keepParent "$APP" "$ZIP"

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/Rekey.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname "Rekey" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG"

echo "Version $VERSION"
ls -lh "$ZIP" "$DMG"
echo "$DIST"
