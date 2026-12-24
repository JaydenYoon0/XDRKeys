#!/bin/zsh
# Builds XDRKeys.app into build/ and installs it to /Applications.
#   ./build.sh             build + install
#   ./build.sh --no-install
#
# Signing: by default the app is ad-hoc signed. macOS then asks for Accessibility permission again after
# every rebuild. To keep the permission across rebuilds, create an untracked `local.env` with:
#   SIGN_IDENTITY="<certificate name or SHA-1>"      # e.g. a self-signed code-signing certificate
#   SIGN_KEYCHAIN="/path/to/keychain"                # optional
#   SIGN_KEYCHAIN_PASSWORD="…"                       # optional, to unlock SIGN_KEYCHAIN
set -e
cd "${0:A:h}"
[ -f local.env ] && source ./local.env
BUNDLE_ID="${BUNDLE_ID:-local.xdrkeys}"
APP=build/XDRKeys.app

rm -rf $APP && mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
if [ ! -f build/XDRKeys.icns ]; then
  swift scripts/make_icon.swift build/XDRKeys.iconset
  iconutil -c icns build/XDRKeys.iconset -o build/XDRKeys.icns
fi
cp build/XDRKeys.icns $APP/Contents/Resources/XDRKeys.icns
swiftc -O -swift-version 5 -target arm64-apple-macos14.0 Sources/*.swift -o $APP/Contents/MacOS/XDRKeys
cat > $APP/Contents/Info.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>XDRKeys</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>XDRKeys</string>
  <key>CFBundleIconFile</key><string>XDRKeys</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST

if [ -n "$SIGN_IDENTITY" ]; then
  [ -n "$SIGN_KEYCHAIN" ] && [ -n "$SIGN_KEYCHAIN_PASSWORD" ] && security unlock-keychain -p "$SIGN_KEYCHAIN_PASSWORD" "$SIGN_KEYCHAIN"
  kc=(); [ -n "$SIGN_KEYCHAIN" ] && kc=(--keychain "$SIGN_KEYCHAIN")
  codesign --force --sign "$SIGN_IDENTITY" "${kc[@]}" $APP
else
  codesign --force --sign - $APP
fi
echo "Built: $APP"

[ "$1" = "--no-install" ] && exit 0
pkill -f "XDRKeys.app/Contents/MacOS/XDRKeys" 2>/dev/null || true
rm -rf /Applications/XDRKeys.app && cp -R $APP /Applications/
echo "Installed: /Applications/XDRKeys.app"
