#!/bin/bash
set -e

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="$PROJECT_DIR/.build/release"
APP_BUNDLE="$PROJECT_DIR/App/BrowserSwitcher.app"

echo "Building BrowserSwitcher..."
swift build -c release --package-path "$PROJECT_DIR"

echo "Assembling app bundle..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents"

cp "$BUILD_DIR/BrowserSwitcher" "$APP_BUNDLE/Contents/MacOS/BrowserSwitcher"
cp "$PROJECT_DIR/App/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
chmod +x "$APP_BUNDLE/Contents/MacOS/BrowserSwitcher"

echo "Registering as URL handler..."
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP_BUNDLE"

echo "Setting as default HTTP/HTTPS handler..."
defaultbrowser="/usr/local/bin/defaultbrowser"
if command -v "$defaultbrowser" &>/dev/null; then
    echo "(Use 'defaultbrowser BrowserSwitcher' to set it as default)"
else
    echo "To set BrowserSwitcher as default browser, run:"
    echo "  open \"$APP_BUNDLE\""
    echo "Then go to System Settings > Desktop & Dock > Default web browser > BrowserSwitcher"
fi

echo ""
echo "Done! To launch:"
echo "  open \"$APP_BUNDLE\""
