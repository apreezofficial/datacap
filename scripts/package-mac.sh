#!/usr/bin/env bash
# Builds DataCap (Mac menu bar app) into dist/DataCap.app, ad-hoc signed.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
BIN="$(swift build -c release --show-bin-path)/DataCapMac"
APP="dist/DataCap.app"
rm -rf dist; mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/DataCap"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>DataCap</string>
<key>CFBundleExecutable</key><string>DataCap</string>
<key>CFBundleIdentifier</key><string>com.apreezofficial.datacap</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSLocationWhenInUseUsageDescription</key><string>DataCap reads the current Wi-Fi network name to know whether you are on your metered hotspot.</string>
<key>NSLocalNetworkUsageDescription</key><string>DataCap shares usage with your paired iPhone.</string>
<key>NSBonjourServices</key><array><string>_datacap._tcp</string></array>
</dict></plist>
PLIST
codesign --force --deep --sign - "$APP"
echo "Built $APP"
