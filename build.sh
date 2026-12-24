#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="ChromecastAIRemote"
APP_BUNDLE="$ROOT_DIR/$APP_NAME.app"
MACOS_DIR="$APP_BUNDLE/Contents/MacOS"

echo "Building $APP_NAME.app..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR"

cat > "$APP_BUNDLE/Contents/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>ChromecastAIRemote</string>
    <key>CFBundleIdentifier</key>
    <string>com.local.chromecast-ai-remote</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Chromecast AI Remote</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.1.0</string>
    <key>CFBundleVersion</key>
    <string>2</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSBluetoothAlwaysUsageDescription</key>
    <string>用于连接 Chromecast 遥控器的 BLE 通道。</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>用于在 Safari 浏览器中实现 Vim 式链接高亮选择与标签页切换。</string>
    <key>NSLocalNetworkUsageDescription</key>
    <string>用于连接局域网内自建的 OpenAI 兼容 Edge TTS 朗读服务。</string>
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsLocalNetworking</key>
        <true/>
    </dict>
</dict>
</plist>
EOF

swiftc -O \
    -framework AppKit \
    -framework CoreBluetooth \
    -framework Carbon \
    -framework ApplicationServices \
    "$ROOT_DIR/Sources/Models.swift" \
    "$ROOT_DIR/Sources/BTLERemoteMonitor.swift" \
    "$ROOT_DIR/Sources/ATVVVoiceMonitor.swift" \
    "$ROOT_DIR/Sources/SystemController.swift" \
    "$ROOT_DIR/Sources/EdgeTTSPlayer.swift" \
    "$ROOT_DIR/Sources/HUDPanels.swift" \
    "$ROOT_DIR/Sources/AIAppAutomation.swift" \
    "$ROOT_DIR/Sources/SafariAutomation.swift" \
    "$ROOT_DIR/Sources/RemoteCoordinator.swift" \
    "$ROOT_DIR/Sources/AppDelegate.swift" \
    "$ROOT_DIR/Sources/main.swift" \
    -o "$MACOS_DIR/$APP_NAME"

SIGN_ID="${CODESIGN_IDENTITY:-}"
if [[ -z "$SIGN_ID" ]]; then
    SIGN_ID="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development:/ {print $2; exit}' || true)"
fi
if [[ -n "$SIGN_ID" ]]; then
    echo "Signing with: $SIGN_ID"
    codesign --force --deep --sign "$SIGN_ID" "$APP_BUNDLE"
else
    echo "Signing with ad-hoc identity (-)"
    codesign --force --deep --sign - "$APP_BUNDLE"
fi
echo "Build succeeded: $APP_BUNDLE"
