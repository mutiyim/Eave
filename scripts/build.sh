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
cp -R Resources/*.lproj "$APP/Contents/Resources/"

# mediaremote-adapter: a framework that /usr/bin/perl loads (never linked), its
# script, and the license the binary has to carry.
ADAPTER="ThirdParty/mediaremote-adapter"
FW="$APP/Contents/Frameworks/MediaRemoteAdapter.framework"
FW_OUT="$PWD/$FW/Versions/A/MediaRemoteAdapter"
mkdir -p "$FW/Versions/A/Resources"
(cd "$ADAPTER" && clang -dynamiclib -fobjc-arc -fvisibility=default -arch arm64 -arch x86_64 \
    -mmacosx-version-min=14.2 -O2 -Iinclude -Isrc src/adapter/*.m src/private/*.m src/utility/*.m \
    -framework Foundation -framework AppKit -framework UniformTypeIdentifiers \
    -install_name @rpath/MediaRemoteAdapter.framework/MediaRemoteAdapter -o "$FW_OUT")
cat > "$FW/Versions/A/Resources/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleExecutable</key>
	<string>MediaRemoteAdapter</string>
	<key>CFBundleIdentifier</key>
	<string>io.github.mutiyim.eave.MediaRemoteAdapter</string>
	<key>CFBundleName</key>
	<string>MediaRemoteAdapter</string>
	<key>CFBundlePackageType</key>
	<string>FMWK</string>
	<key>CFBundleShortVersionString</key>
	<string>0.9.1</string>
	<key>CFBundleVersion</key>
	<string>1</string>
</dict>
</plist>
PLIST
ln -s A "$FW/Versions/Current"
ln -s Versions/Current/MediaRemoteAdapter "$FW/MediaRemoteAdapter"
ln -s Versions/Current/Resources "$FW/Resources"
cp "$ADAPTER/bin/mediaremote-adapter.pl" "$APP/Contents/Resources/"
cp "$ADAPTER/LICENSE" "$APP/Contents/Resources/mediaremote-adapter-LICENSE.txt"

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
    codesign --force --sign "$IDENTITY" "$FW" >/dev/null
    codesign --force --sign "$IDENTITY" "$APP" >/dev/null
    echo "Signed with a development certificate"
else
    codesign --force --sign - "$FW" >/dev/null
    codesign --force --sign - "$APP" >/dev/null
    echo "Signed ad hoc (permissions may reset after each rebuild)"
fi
echo "Built $APP"

if [[ "$RUN" == 1 ]]; then
    pkill -x Eave 2>/dev/null || true
    # It quits cleanly on SIGTERM, which takes a moment; `open` would only find the old copy.
    for _ in {1..30}; do pgrep -x Eave >/dev/null || break; sleep 0.1; done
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
