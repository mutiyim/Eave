#!/usr/bin/env bash
# Builds Eave.app into ./build. Pass --run to (re)launch it afterwards.
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="release"
RUN=0
for arg in "$@"; do
    case "$arg" in
        --debug) CONFIG="debug" ;;
        --run) RUN=1 ;;
    esac
done

swift build -c "$CONFIG"
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"

APP="build/Eave.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Eave" "$APP/Contents/MacOS/Eave"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Sign with a stable identity when one exists. macOS ties privacy permissions
# (Accessibility, Automation, Calendar) to the signature; an ad-hoc signature
# changes on every build, which silently drops those permissions.
# Override with EAVE_SIGN_IDENTITY="<name or hash>".
IDENTITY="${EAVE_SIGN_IDENTITY:-}"
if [[ -z "$IDENTITY" ]]; then
    IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null \
        | awk -F'"' '/Apple Development|Developer ID Application/ { print $2; exit }')"
fi
if [[ -n "$IDENTITY" ]]; then
    codesign --force --sign "$IDENTITY" "$APP" >/dev/null
    echo "Signed with a development certificate"
else
    codesign --force --sign - "$APP" >/dev/null
    echo "Signed ad hoc (permissions may reset after each rebuild)"
fi
echo "Built $APP"

if [[ "$RUN" == 1 ]]; then
    pkill -x Eave 2>/dev/null || true
    # If a copy is installed in /Applications, refresh it and run that one,
    # so there is never an outdated copy running.
    if [[ -d /Applications/Eave.app ]]; then
        rm -rf /Applications/Eave.app
        ditto "$APP" /Applications/Eave.app
        echo "Updated /Applications/Eave.app"
        open /Applications/Eave.app
    else
        open "$APP"
    fi
fi
