#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Sketchink"
BUNDLE_ID="com.iggylove.sketchink"
BUILD_APP="$PROJECT_DIR/build/$APP_NAME.app"
INSTALL_APP="/Applications/$APP_NAME.app"

echo "==> Building $APP_NAME (release)..."
cd "$PROJECT_DIR"
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/$APP_NAME"
if [[ ! -x "$BIN_PATH" ]]; then
    echo "ERROR: Built binary not found at $BIN_PATH"
    exit 1
fi

echo "==> Packaging $BUILD_APP..."
rm -rf "$BUILD_APP"
mkdir -p "$BUILD_APP/Contents/MacOS" "$BUILD_APP/Contents/Resources"
cp "$BIN_PATH" "$BUILD_APP/Contents/MacOS/$APP_NAME"

if [[ -f "$PROJECT_DIR/Resources/AppIcon.icns" ]]; then
    cp "$PROJECT_DIR/Resources/AppIcon.icns" "$BUILD_APP/Contents/Resources/AppIcon.icns"
fi
if [[ -f "$PROJECT_DIR/Resources/AppIconPreview.png" ]]; then
    cp "$PROJECT_DIR/Resources/AppIconPreview.png" "$BUILD_APP/Contents/Resources/AppIconPreview.png"
fi

cat > "$BUILD_APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundleDisplayName</key>
    <string>$APP_NAME</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSScreenCaptureUsageDescription</key>
    <string>Sketchink captures selected screen regions so you can annotate them and copy straight to the clipboard.</string>
</dict>
</plist>
EOF

echo "==> Code-signing bundle..."
codesign --force --deep --sign - --identifier "$BUNDLE_ID" "$BUILD_APP"

if [[ "${1:-}" == "--install" ]]; then
    echo "==> Stopping existing instance (if running)..."
    pkill -x "$APP_NAME" 2>/dev/null || true
    sleep 0.35
    echo "==> Installing to $INSTALL_APP..."
    rm -rf "$INSTALL_APP"
    cp -R "$BUILD_APP" "$INSTALL_APP"
    codesign --force --deep --sign - --identifier "$BUNDLE_ID" "$INSTALL_APP"
    touch "$INSTALL_APP"
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$INSTALL_APP" 2>/dev/null || true
    echo "==> Installed: $INSTALL_APP"
else
    echo "==> Built: $BUILD_APP (pass --install to install into /Applications)"
fi
