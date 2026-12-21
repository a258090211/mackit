#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_BUNDLE="/Applications/MacKit.app"
BIN_PATH="$APP_BUNDLE/Contents/MacOS/MacKit"
PLIST_AGENT="$HOME/Library/LaunchAgents/com.local.mackit.plist"

mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
cp "$PROJECT_DIR/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
if [ -f "$PROJECT_DIR/Resources/AppIcon.icns" ]; then
  cp "$PROJECT_DIR/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
fi

echo "==> Compiling mackit-fan-ctl helper..."
swiftc -O \
  -target "$(uname -m)-apple-macos13.0" \
  "$PROJECT_DIR/Helper/mackit-fan-ctl.swift" \
  -o "$APP_BUNDLE/Contents/Resources/mackit-fan-ctl" \
  -framework IOKit

echo "==> Compiling MacKit..."
swiftc -O \
  -target "$(uname -m)-apple-macos13.0" \
  "$PROJECT_DIR/src/SingleInstanceGuard.swift" \
  "$PROJECT_DIR/src/NativeDDC.swift" \
  "$PROJECT_DIR/src/GlassPopoverPanel.swift" \
  "$PROJECT_DIR/src/PanelDesignSystem.swift" \
  "$PROJECT_DIR/src/DisplayEnhancements.swift" \
  "$PROJECT_DIR/src/HardwareControl.swift" \
  "$PROJECT_DIR/src/LogitechButtonDiverter.swift" \
  "$PROJECT_DIR/src/DockSwipeSimulator.swift" \
  "$PROJECT_DIR/src/MouseFixEngine.swift" \
  "$PROJECT_DIR/src/MouseSettingsWindow.swift" \
  "$PROJECT_DIR/src/SystemMonitor.swift" \
  "$PROJECT_DIR/src/SystemStatusPopover.swift" \
  "$PROJECT_DIR/src/UpdateManager.swift" \
  "$PROJECT_DIR/src/CalendarEngine.swift" \
  "$PROJECT_DIR/src/CalendarFullscreenAlert.swift" \
  "$PROJECT_DIR/src/WeatherEngine.swift" \
  "$PROJECT_DIR/src/WeatherView.swift" \
  "$PROJECT_DIR/src/CalendarPopover.swift" \
  "$PROJECT_DIR/src/MolePopover.swift" \
  "$PROJECT_DIR/src/ControlCenterPopover.swift" \
  "$PROJECT_DIR/src/main.swift" \
  -o "$BIN_PATH" \
  -framework Cocoa -framework SwiftUI -framework EventKit -framework CoreGraphics -framework IOKit -framework Carbon -framework Metal -framework QuartzCore

echo "==> Signing MacKit.app..."
if security find-identity -v -p codesigning | grep -q "aerospace-codesign-certificate"; then
  codesign --force --deep --sign "aerospace-codesign-certificate" --identifier "com.local.mackit" "$APP_BUNDLE"
else
  codesign --force --deep --sign - --identifier "com.local.mackit" "$APP_BUNDLE"
fi

echo "==> Registering with LaunchServices..."
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP_BUNDLE"

echo "==> Restarting MacKit..."
launchctl bootout "gui/$(id -u)/com.local.mackit" 2>/dev/null || true
pkill -f "$BIN_PATH" 2>/dev/null || true
sleep 0.3
launchctl bootstrap "gui/$(id -u)" "$PLIST_AGENT"
sleep 0.6

echo "==> Running process:"
ps -o pid,rss,etime,comm -p "$(pgrep -f "$BIN_PATH" | head -n 1)"
