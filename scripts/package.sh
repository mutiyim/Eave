#!/usr/bin/env bash
# Builds a release and packages it as dist/Eave-<version>.dmg for GitHub Releases.
set -euo pipefail
cd "$(dirname "$0")/.."

# Checked before building, so a missing certificate doesn't cost a build.
CERT="scripts/release-cert.pem"
KEYCHAIN="${EAVE_KEYCHAIN:-$HOME/Library/Keychains/login.keychain-db}"
if [[ -z "${EAVE_RELEASE_IDENTITY:-}" && "${EAVE_AD_HOC:-}" != 1 ]]; then
    if [[ ! -f "$CERT" ]]; then
        echo "No release certificate yet. Run ./scripts/create-release-identity.sh once." >&2
        exit 1
    fi
    CERT_HASH="$(/usr/bin/openssl x509 -in "$CERT" -noout -fingerprint -sha1 | sed 's/.*=//; s/://g')"
    if ! security find-identity -p codesigning "$KEYCHAIN" | grep -q "$CERT_HASH"; then
        echo "The key for $CERT is not in your keychain. Import its backup; don't create a new one." >&2
        echo "To package without it, for yourself only: EAVE_AD_HOC=1 $0" >&2
        exit 1
    fi
fi

# Ad hoc on purpose: signing again leaves remains of the old signature in the
# binary, and a personal certificate would leave your name and email there.
EAVE_SIGN_IDENTITY=- ./scripts/build.sh

VERSION="$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)"
APP="build/Eave.app"

# Drop debug and local symbols. They carry absolute build paths, which would
# publish the builder's macOS user name inside the released binary.
FW="$APP/Contents/Frameworks/MediaRemoteAdapter.framework"
strip -S -x "$APP/Contents/MacOS/Eave" "$FW/Versions/A/MediaRemoteAdapter"

# Signing. macOS ties privacy permissions to the signature, so every release has to
# carry the same certificate: the one from scripts/create-release-identity.sh.
# A personal "Apple Development" certificate won't do: it has your Apple ID email
# in its name, and anyone can read that from a downloaded app.
# Set EAVE_RELEASE_IDENTITY to a "Developer ID Application" certificate to sign for
# notarization instead (hardened runtime; not tested yet), or EAVE_AD_HOC=1 for a
# throwaway package.
if [[ -n "${EAVE_RELEASE_IDENTITY:-}" ]]; then
    # Inside out: the framework first, then the app that seals it.
    codesign --force --options runtime --timestamp --sign "$EAVE_RELEASE_IDENTITY" "$FW"
    codesign --force --options runtime --timestamp \
        --entitlements Resources/Eave.entitlements \
        --sign "$EAVE_RELEASE_IDENTITY" "$APP"
    echo "Signed with $EAVE_RELEASE_IDENTITY"
elif [[ "${EAVE_AD_HOC:-}" == 1 ]]; then
    codesign --force --sign - "$FW"
    codesign --force --sign - "$APP"
    echo "Signed ad hoc: don't publish this, it would reset everyone's permissions"
else
    codesign --force --sign "$CERT_HASH" --keychain "$KEYCHAIN" "$FW"
    codesign --force --sign "$CERT_HASH" --keychain "$KEYCHAIN" "$APP"
    # What macOS checks before it applies the permissions given to an older version.
    codesign --verify -R="identifier \"io.github.mutiyim.eave\" and certificate leaf = H\"$CERT_HASH\"" "$APP"
    echo "Signed with the Eave release certificate"
fi
codesign --verify --strict --deep "$APP"
if grep -rqa "Apple Development" "$APP"; then
    echo "$APP still contains a personal certificate. Not packaging it." >&2
    exit 1
fi

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

mkdir -p dist
DMG="dist/Eave-$VERSION.dmg"
rm -f "$DMG"
hdiutil create -volname "Eave $VERSION" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null

echo "Wrote $DMG"
shasum -a 256 "$DMG"
