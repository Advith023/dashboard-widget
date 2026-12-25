#!/bin/zsh
# Usage: ./build.sh
# Builds "Dashboard Widget.app", puts it in Applications and opens it. Run it again to update.
# Optional: PANEL_DIR=/path ./build.sh takes the list from a separate control panel server (a folder with projects.json
# and server.py) instead of the widget's own. Later builds remember it; PANEL_DIR= ./build.sh turns it off.
set -e
if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "This needs Apple's free Command Line Tools. Install them with:  xcode-select --install"
  echo "Then run ./build.sh again."
  exit 1
fi
if [ "$(sw_vers -productVersion | cut -d. -f1)" -lt 14 ]; then echo "This needs macOS 14 or later."; exit 1; fi

HERE="$(cd "$(dirname "$0")" && pwd)"
APPS="/Applications"
[ -w "$APPS" ] || { APPS="$HOME/Applications"; mkdir -p "$APPS"; }
APP="$APPS/Dashboard Widget.app"
if [ -z "${PANEL_DIR+set}" ]; then
  PANEL_DIR="$(plutil -extract PanelDir raw "$APP/Contents/Info.plist" 2>/dev/null)" || PANEL_DIR=""
fi
if [ -n "$PANEL_DIR" ] && [ ! -f "$PANEL_DIR/projects.json" ]; then echo "No projects.json in $PANEL_DIR."; exit 1; fi

echo "Building (this can take a minute)..."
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
plutil -insert CFBundleShortVersionString -string 1.1 "$P"
plutil -insert LSMinimumSystemVersion -string 14.0 "$P"
plutil -insert LSUIElement -bool true "$P"
if [ -n "$PANEL_DIR" ]; then plutil -insert PanelDir -string "$PANEL_DIR" "$P"; fi
plutil -insert NSAppTransportSecurity -json '{"NSAllowsLocalNetworking":true}' "$P"
codesign --force --sign - "$NEW"
pkill -x DashboardWidget && sleep 1 || true
rm -rf "$APP"
mv "$NEW" "$APP"
open "$APP"
echo "Done. The widget is on your screen, and the app is in $APPS."
