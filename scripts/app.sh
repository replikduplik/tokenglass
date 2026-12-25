#!/bin/sh
# Builds Tokenglass.app for local use (ad-hoc signature): scripts/app.sh → .build/Tokenglass.app
set -eu
cd "$(dirname "$0")/.."
swift build -c release --product Tokenglass
BIN="$(swift build -c release --show-bin-path)"
APP=.build/Tokenglass.app
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/Tokenglass" "$APP/Contents/MacOS/Tokenglass"
mkdir -p "$APP/Contents/Frameworks"
rm -rf "$APP/Contents/Frameworks/Sparkle.framework"
ditto "$BIN/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
cp Info.plist "$APP/Contents/Info.plist"
cp assets/AppIcon.icns "$APP/Contents/Resources/"
# The local build has its own identifier, so its settings don't mix with the released version's.
plutil -replace CFBundleIdentifier -string local.tokenglass "$APP/Contents/Info.plist"
# Keeps the local build from replacing itself with the released version.
plutil -remove SUFeedURL "$APP/Contents/Info.plist"
codesign --force --sign - "$APP/Contents/Frameworks/Sparkle.framework"
codesign --force --sign - "$APP"
echo "$PWD/$APP"
