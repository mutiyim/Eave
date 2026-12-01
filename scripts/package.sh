#!/usr/bin/env bash
# Builds a release and packages it as dist/Eave-<version>.dmg for GitHub Releases.
set -euo pipefail
cd "$(dirname "$0")/.."

./scripts/build.sh

VERSION="$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)"
APP="build/Eave.app"

# Drop debug and local symbols. They carry absolute build paths, which would
# publish the builder's macOS user name inside the released binary.
strip -S -x "$APP/Contents/MacOS/Eave"

# Signing. A personal "Apple Development" certificate carries your Apple ID
# email in its name, and anyone can read it from a downloaded app, so releases
# are signed ad hoc by default. Set EAVE_RELEASE_IDENTITY to a
# "Developer ID Application" certificate to sign for notarization instead
# (hardened runtime; that path has not been tested yet).
if [[ -n "${EAVE_RELEASE_IDENTITY:-}" ]]; then
    codesign --force --options runtime --timestamp \
        --entitlements Resources/Eave.entitlements \
        --sign "$EAVE_RELEASE_IDENTITY" "$APP"
    echo "Signed with $EAVE_RELEASE_IDENTITY"
else
    codesign --force --sign - "$APP"
    echo "Signed ad hoc"
fi
codesign --verify --strict "$APP"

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
