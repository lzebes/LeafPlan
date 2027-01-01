#!/bin/bash
# Builds build/LeafPlan.app. Needs only the Xcode Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")"
APP="build/LeafPlan.app"
TARGET="arm64-apple-macos13.0"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "Compiling…"
swiftc -O -target $TARGET -o "$APP/Contents/Resources/leafplan-enforcer" Sources/Shared/*.swift Sources/Enforcer/*.swift & HELPER=$!
swiftc -O -target $TARGET -parse-as-library -o "$APP/Contents/MacOS/LeafPlan" Sources/Shared/*.swift Sources/App/*.swift & MAIN=$!
swiftc -target $TARGET -parse-as-library -o build/make-icon Sources/App/Leaf.swift Scripts/make-icon.swift & ICON=$!
wait $HELPER
wait $MAIN
wait $ICON

cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/com.leafplan.enforcer.plist Resources/install-helper.sh Resources/uninstall-helper.sh "$APP/Contents/Resources/"
build/make-icon build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf build/AppIcon.iconset build/make-icon

codesign --force --deep -s - "$APP" >/dev/null 2>&1
echo "Built $APP"
