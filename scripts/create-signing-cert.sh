#!/bin/bash
# Creates a stable self-signed code-signing identity "Rekey Local Signing" in the login keychain.
# With a stable identity macOS keeps the Accessibility permission across rebuilds
# (ad-hoc signatures change on every build and reset it).
#
# Run once, by hand. macOS asks for your login password to trust the certificate for code signing.
set -euo pipefail

NAME="Rekey Local Signing"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if security find-identity -v -p codesigning | grep -q "\"$NAME\""; then
    echo "Identity \"$NAME\" already exists:"
    security find-identity -v -p codesigning | grep "\"$NAME\""
    exit 0
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
# The p12 password only protects the temporary file during import.
P12_PASS="$(uuidgen)"

cat > "$TMP/cert.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
EOF

# /usr/bin/openssl is LibreSSL: its PKCS#12 output imports into the keychain without "-legacy".
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
    -config "$TMP/cert.cnf" -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
    -name "$NAME" -passout "pass:$P12_PASS" -out "$TMP/identity.p12"

# -T lets codesign use the private key without a prompt on every build.
security import "$TMP/identity.p12" -k "$KEYCHAIN" -P "$P12_PASS" -T /usr/bin/codesign
# Trust the certificate for code signing (user trust domain; asks for the login password).
security add-trusted-cert -r trustRoot -p codeSign -k "$KEYCHAIN" "$TMP/cert.pem"

echo
security find-identity -v -p codesigning | grep "\"$NAME\"" \
    && echo "Done: \"$NAME\" is ready for codesign." \
    && echo "The first build shows \"codesign wants to access key ... in your keychain\":" \
    && echo "enter your login password and click Always Allow (once; -T alone is not enough on current macOS)." \
    || { echo "The identity was imported but is not valid for code signing." >&2; exit 1; }
