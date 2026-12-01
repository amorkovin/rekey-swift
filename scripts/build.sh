#!/bin/bash
# Builds Rekey.app into build/DerivedData and verifies its signature.
# Usage: scripts/build.sh [Debug|Release]   (default: Debug)
set -euo pipefail
CONFIGURATION="${1:-Debug}"
source "$(dirname "$0")/common.sh"

xcodebuild build \
    -project Rekey.xcodeproj \
    -scheme Rekey \
    -configuration "$CONFIGURATION" \
    -destination 'platform=macOS' \
    -derivedDataPath "$DERIVED_DATA" \
    -quiet \
    CODE_SIGN_IDENTITY="$SIGNING_IDENTITY"

APP="$DERIVED_DATA/Build/Products/$CONFIGURATION/Rekey.app"
codesign --verify --deep --strict --verbose=1 "$APP"
echo "Signed with: $(codesign -dvv "$APP" 2>&1 | grep -E '^(Authority|Signature)=' | head -1)"
echo "$APP"
