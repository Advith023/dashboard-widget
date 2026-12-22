#!/bin/zsh
# Usage: ./build.sh   (set PANEL_DIR first if the control panel is somewhere else)
# Builds "Dashboard Widget.app" into /Applications and opens it. Needs Apple's Command Line Tools (swiftc).
set -e
PANEL_DIR="${PANEL_DIR:-$HOME/Claude storage/control-panel}"
[ -f "$PANEL_DIR/projects.json" ] || { echo "No projects.json in $PANEL_DIR. Set PANEL_DIR."; exit 1; }
HERE="$(cd "$(dirname "$0")" && pwd)"
APP="/Applications/Dashboard Widget.app"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
NEW="$TMP/Dashboard Widget.app"
mkdir -p "$NEW/Contents/MacOS" "$NEW/Contents/Resources"
cp "$HERE/AppIcon.icns" "$NEW/Contents/Resources/"
swiftc -O -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macosx14.0" \
  "$HERE/Widget.swift" -o "$NEW/Contents/MacOS/DashboardWidget"
P="$NEW/Contents/Info.plist"
plutil -create xml1 "$P"
plutil -insert CFBundleIdentifier -string com.advith023.dashboard-widget "$P"
plutil -insert CFBundleName -string "Dashboard Widget" "$P"
plutil -insert CFBundleExecutable -string DashboardWidget "$P"
plutil -insert CFBundleIconFile -string AppIcon "$P"
plutil -insert CFBundlePackageType -string APPL "$P"
plutil -insert CFBundleShortVersionString -string 1.0 "$P"
plutil -insert LSMinimumSystemVersion -string 14.0 "$P"
plutil -insert LSUIElement -bool true "$P"
plutil -insert PanelDir -string "$PANEL_DIR" "$P"
plutil -insert NSAppTransportSecurity -json '{"NSAllowsLocalNetworking":true}' "$P"
codesign --force --sign - "$NEW"
pkill -x DashboardWidget && sleep 1 || true
rm -rf "$APP"
mv "$NEW" "$APP"
open "$APP"
echo "Built and opened $APP"
