#!/bin/sh
# Tokenglass.app üretir (yerel kullanım, ad-hoc imza): scripts/app.sh → .build/Tokenglass.app
set -eu
cd "$(dirname "$0")/.."
swift build -c release --product Tokenglass
BIN="$(swift build -c release --show-bin-path)"
APP=.build/Tokenglass.app
mkdir -p "$APP/Contents/MacOS"
cp "$BIN/Tokenglass" "$APP/Contents/MacOS/Tokenglass"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Tokenglass</string>
<key>CFBundleIdentifier</key><string>local.tokenglass</string>
<key>CFBundleName</key><string>Tokenglass</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
codesign --force --sign - "$APP"
echo "$PWD/$APP"
