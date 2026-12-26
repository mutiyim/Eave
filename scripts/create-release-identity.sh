#!/usr/bin/env bash
# Run once, ever. Creates the certificate that signs Eave's releases.
#
# macOS ties privacy permissions to an app's signature. Signing every release with
# the same certificate lets them survive an update; it does not replace
# notarization. The private key goes into your login keychain and never into the
# repository. scripts/release-cert.pem is its public half and should be committed.
#
# Keep a backup of the key (Keychain Access > My Certificates > "Eave Release
# Signing" > Export). Without it, the next release is a different app to macOS and
# everyone has to grant their permissions again.
set -euo pipefail
cd "$(dirname "$0")/.."

CERT="scripts/release-cert.pem"
NAME="Eave Release Signing"
KEYCHAIN="${EAVE_KEYCHAIN:-$HOME/Library/Keychains/login.keychain-db}"

if [[ -e "$CERT" ]]; then
    echo "$CERT already exists. A new certificate would reset every user's permissions." >&2
    exit 1
fi

umask 077
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/cert.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF

# Apple's own openssl: the .p12 files newer versions write can't be imported.
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -config "$TMP/cert.cnf" \
    -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
/usr/bin/openssl rand -hex 24 > "$TMP/pass"
/usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -name "$NAME" \
    -out "$TMP/identity.p12" -passout "file:$TMP/pass"
security import "$TMP/identity.p12" -k "$KEYCHAIN" -P "$(cat "$TMP/pass")" -T /usr/bin/codesign >/dev/null

cp "$TMP/cert.pem" "$CERT"
chmod 644 "$CERT"
echo "Created \"$NAME\". Commit $CERT and back up the key (see the top of this script)."
