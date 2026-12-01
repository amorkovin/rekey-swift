#!/bin/bash
# Runs the RekeyTests unit tests.
# Usage: scripts/test.sh [extra xcodebuild args, e.g. -only-testing:RekeyTests/AppSettingsTests]
set -euo pipefail
source "$(dirname "$0")/common.sh"

xcodebuild test \
    -project Rekey.xcodeproj \
    -scheme Rekey \
    -destination 'platform=macOS' \
    -derivedDataPath "$DERIVED_DATA" \
    -quiet \
    CODE_SIGN_IDENTITY="$SIGNING_IDENTITY" \
    "$@"
echo "Tests passed."
