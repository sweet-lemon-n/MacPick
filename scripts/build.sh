#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

export CLANG_MODULE_CACHE_PATH="$PWD/.build/clangcache"
export SWIFT_MODULECACHE_PATH="$PWD/.build/modulecache"
mkdir -p .build/clangcache .build/modulecache

SWIFT_BUILD_ARGS=(--disable-sandbox --cache-path "$PWD/.build/cache" --config-path "$PWD/.build/config" --security-path "$PWD/.build/security" -c release)

echo "▸ Building MacPick (release)…"
swift build "${SWIFT_BUILD_ARGS[@]}" --product MacPick
swift build "${SWIFT_BUILD_ARGS[@]}" --product MacPickPreview
BIN_PATH="$(swift build --disable-sandbox --cache-path "$PWD/.build/cache" --config-path "$PWD/.build/config" --security-path "$PWD/.build/security" -c release --show-bin-path)"

APP="dist/MacPick.app"
APPEX="$APP/Contents/PlugIns/MacPickPreview.appex"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Packaging/AppInfo.plist)"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" \
         "$APPEX/Contents/MacOS" "$APPEX/Contents/Resources"

cp "$BIN_PATH/MacPick" "$APP/Contents/MacOS/MacPick"
cp "$BIN_PATH/MacPickPreview" "$APPEX/Contents/MacOS/MacPickPreview"
cp Packaging/AppInfo.plist "$APP/Contents/Info.plist"
cp Packaging/PreviewInfo.plist "$APPEX/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Resources/AppIcon-1024.png "$APP/Contents/Resources/AppIcon.png"
cp tools/License.txt "$APP/Contents/Resources/7-Zip-License.txt"
printf 'APPL????' > "$APP/Contents/PkgInfo"

if [[ ! -x tools/7zz-arm64 ]]; then
  lipo -thin arm64 tools/7zz -output tools/7zz-arm64
fi
cp tools/7zz-arm64 "$APP/Contents/Resources/7zz"
chmod +x "$APP/Contents/Resources/7zz"

# Helpers are executable resources; sign them before sealing their bundles.
codesign --force --sign - --timestamp=none "$APP/Contents/Resources/7zz" >/dev/null

# App extensions must be sandboxed to be discovered by PlugInKit.
codesign --force --sign - --timestamp=none \
  --entitlements Packaging/Preview.entitlements \
  "$APPEX/Contents/MacOS/MacPickPreview" >/dev/null
codesign --force --sign - --timestamp=none \
  --entitlements Packaging/Preview.entitlements \
  "$APPEX" >/dev/null
codesign --force --sign - --timestamp=none "$APP" >/dev/null

codesign --verify --deep --strict "$APP"
echo "▸ Signed (ad-hoc) and verified"

mkdir -p dist
rm -f "dist/MacPick-$VERSION.zip"
ditto -c -k --sequesterRsrc --keepParent "$APP" "dist/MacPick-$VERSION.zip"

echo
echo "App:  $APP"
echo "Zip:  dist/MacPick-$VERSION.zip"
echo -n "Bundle size: "; du -sh "$APP" | awk '{print $1}'
echo -n "Zip size:    "; du -sh "dist/MacPick-$VERSION.zip" | awk '{print $1}'
echo -n "Architecture: "; lipo -info "$APP/Contents/MacOS/MacPick" 2>/dev/null || file "$APP/Contents/MacOS/MacPick"
