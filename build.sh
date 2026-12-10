#!/bin/bash
# Build 2fold.app with Swift Package Manager (no Xcode needed).
#
#   ./build.sh             build into build/2fold.app
#   ./build.sh --selftest  build, then check the editor and renderer (no window opens)
#   ./build.sh --install   build, then replace /Applications/2fold.app and open it
set -euo pipefail
cd "$(dirname "$0")"

APP="build/2fold.app"
EXT="$APP/Contents/PlugIns/TwofoldQuickLook.appex"

swift build -c release
BIN="$(swift build -c release --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$EXT/Contents/MacOS" "$EXT/Contents/Resources"
cp "$BIN/Twofold" "$APP/Contents/MacOS/2fold"
cp "$BIN/TwofoldQuickLook" "$EXT/Contents/MacOS/TwofoldQuickLook"
# Leave out the debug maps: they list the build folder's full path, which names the account.
strip -S -x "$APP/Contents/MacOS/2fold" "$EXT/Contents/MacOS/TwofoldQuickLook"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/QuickLook-Info.plist "$EXT/Contents/Info.plist"
# The platform and SDK keys Xcode writes into every bundle. macOS needs them to start the
# Finder preview (without them it fails before any of 2fold's code runs).
SDK_VERSION="$(xcrun --show-sdk-version)"
SDK_BUILD="$(xcrun --show-sdk-build-version 2>/dev/null || echo unknown)"
for PLIST in "$APP/Contents/Info.plist" "$EXT/Contents/Info.plist"; do
  /usr/libexec/PlistBuddy \
    -c "Add :CFBundleSupportedPlatforms array" -c "Add :CFBundleSupportedPlatforms:0 string MacOSX" \
    -c "Add :DTPlatformName string macosx" \
    -c "Add :DTPlatformVersion string $SDK_VERSION" \
    -c "Add :DTPlatformBuild string $SDK_BUILD" \
    -c "Add :DTSDKName string macosx$SDK_VERSION" \
    -c "Add :DTSDKBuild string $SDK_BUILD" \
    -c "Add :DTCompiler string com.apple.compilers.llvm.clang.1_0" \
    -c "Add :BuildMachineOSBuild string $(sw_vers -buildVersion)" \
    "$PLIST"
done
plutil -lint -s "$APP/Contents/Info.plist" "$EXT/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp "Resources/Feature Tour.md" THIRD-PARTY-NOTICES.md "$APP/Contents/Resources/"

# The reading view: 2fold's page and the libraries it draws with.
rsync -a --exclude '.DS_Store' Web/ "$APP/Contents/Resources/Web/"
# The Finder preview gets the same drawing code, minus what it can't use (page scripts, diagrams).
rsync -a --exclude '.DS_Store' --exclude 'mermaid.min.js' --exclude 'index.html' --exclude 'twofold.js' \
  Web/ "$EXT/Contents/Resources/Web/"

# Ad-hoc signatures: enough to run on this Mac. The Finder preview must be sandboxed to load.
codesign --force --sign - --entitlements Resources/QuickLook.entitlements "$EXT"
codesign --force --sign - "$APP"
codesign --verify --strict --deep "$APP"
echo "Built $APP ($(defaults read "$PWD/$APP/Contents/Info" CFBundleShortVersionString))"

case "${1:-}" in
  --selftest)
    "$APP/Contents/MacOS/2fold" --selftest
    ;;
  --install)
    if pgrep -x 2fold >/dev/null; then
      osascript -e 'quit app "2fold"' >/dev/null 2>&1 || true
      sleep 1
      pkill -x 2fold || true
    fi
    rm -rf /Applications/2fold.app
    ditto "$APP" /Applications/2fold.app
    # Finder keeps icons in a cache; a fresh date and re-registering make it look again.
    touch /Applications/2fold.app
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/2fold.app
    # Register the Finder preview and clear Quick Look's cache so the new one is used.
    pluginkit -a /Applications/2fold.app/Contents/PlugIns/TwofoldQuickLook.appex >/dev/null 2>&1 || true
    qlmanage -r >/dev/null 2>&1 || true
    open /Applications/2fold.app
    echo "Installed and started /Applications/2fold.app"
    ;;
esac
