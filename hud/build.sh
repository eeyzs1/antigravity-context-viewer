#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="AGY-Context HUD.app"
APP_DIR="${1:-$HOME/Applications/$APP_NAME}"

mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

swiftc -O -framework Cocoa -framework CoreGraphics \
  "$SCRIPT_DIR/AGYContextHUD.swift" \
  -o "$APP_DIR/Contents/MacOS/AGYContextHUD"

cp "$SCRIPT_DIR/hud-bridge.mjs" "$APP_DIR/Contents/Resources/hud-bridge.mjs"

cat > "$APP_DIR/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
  <key>CFBundleExecutable</key><string>AGYContextHUD</string>
  <key>CFBundleIdentifier</key><string>com.eeyzs1.agy-context-hud</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>AGY-Context HUD</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP_DIR" >/dev/null 2>&1 || true
echo "Built $APP_DIR"
