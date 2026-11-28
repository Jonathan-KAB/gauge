#!/usr/bin/env bash
# Builds a release binary and wraps it in Gauge.app (no Xcode required).
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-0.1.0}"
APP="build/Gauge.app"

swift build -c release
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Gauge "$APP/Contents/MacOS/Gauge"

# App icon is drawn in code (AppIconView), exported to an iconset, then compiled to .icns.
ICONSET="$(mktemp -d)/AppIcon.iconset"
.build/release/Gauge --iconset "$ICONSET"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Gauge</string>
    <key>CFBundleDisplayName</key><string>Gauge</string>
    <key>CFBundleIdentifier</key><string>io.github.gauge-monitor.Gauge</string>
    <key>CFBundleExecutable</key><string>Gauge</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key><string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>NSHumanReadableCopyright</key><string>MIT License</string>
</dict>
</plist>
PLIST

# Ad-hoc sign so the app launches locally and "Launch at login" can register.
codesign --force --deep --sign - "$APP"
echo "Built $APP"
