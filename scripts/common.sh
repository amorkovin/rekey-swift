# Shared setup for build.sh and test.sh (sourced, not executed).

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

# xcode-select may point at the Command Line Tools; xcodebuild needs the full Xcode.
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

DERIVED_DATA="$ROOT/build/DerivedData"
SIGNING_IDENTITY_NAME="Rekey Local Signing"

# The stable self-signed identity keeps Accessibility across rebuilds (scripts/create-signing-cert.sh);
# without it, sign ad-hoc.
if security find-identity -v -p codesigning 2>/dev/null | grep -q "\"$SIGNING_IDENTITY_NAME\""; then
    SIGNING_IDENTITY="$SIGNING_IDENTITY_NAME"
else
    SIGNING_IDENTITY="-"
    echo "note: \"$SIGNING_IDENTITY_NAME\" not found, signing ad-hoc (Accessibility resets on every build;" \
         "run scripts/create-signing-cert.sh once)" >&2
fi

command -v xcodegen >/dev/null || { echo "error: xcodegen is not installed (brew install xcodegen)" >&2; exit 1; }
xcodegen generate --quiet
