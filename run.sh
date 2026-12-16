#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"

APP_NAME="ChatGPT"
BUNDLE_ID="io.github.oscarceran-art.floating-pill"
APP_BUNDLE="$PWD/$APP_NAME.app"
PACKAGE=false
if [[ "${1:-}" == "--package" ]]; then
    PACKAGE=true
    APP_BUNDLE="$PWD/.build/distribution/$APP_NAME.app"
elif [[ "$#" != 0 ]]; then
    echo "Usage: $0 [--package]" >&2
    exit 2
fi
EXECUTABLE="ChatGPTPill"

if [[ -e "$APP_BUNDLE" || -L "$APP_BUNDLE" ]]; then
    existing_id="$(plutil -extract CFBundleIdentifier raw "$APP_BUNDLE/Contents/Info.plist" 2>/dev/null || true)"
    if [[ -L "$APP_BUNDLE" || "$existing_id" != "$BUNDLE_ID" ]]; then
        echo "Refusing to replace an unrelated app at $APP_BUNDLE" >&2
        exit 1
    fi
fi

# The installed macOS 27 Command Line Tools SDK ships SwiftUI's @State macro
# without the SwiftUIMacros plugin. Building against the macOS 26.5 SDK avoids
# that toolchain gap while still providing the native Liquid Glass APIs.
if [[ -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ]]; then
    export SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
fi

echo "▸ Building $APP_NAME (release)..."
swift build -c release --product "$EXECUTABLE"

BIN_DIR="$(swift build -c release --show-bin-path)"
BIN_PATH="$BIN_DIR/$EXECUTABLE"

if [[ ! -x "$BIN_PATH" ]]; then
    echo "Build failed: $BIN_PATH not found" >&2
    exit 1
fi

if [[ "$PACKAGE" == false ]]; then
    echo "▸ Stopping old instance..."
    pkill -x "$EXECUTABLE" 2>/dev/null || true
fi

echo "▸ Assembling $APP_NAME.app..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$EXECUTABLE"
chmod +x "$APP_BUNDLE/Contents/MacOS/$EXECUTABLE"

# Bundle Inter so the pill uses the same typeface on machines without it installed.
if [[ -d "$PWD/Fonts" ]]; then
    mkdir -p "$APP_BUNDLE/Contents/Resources/Fonts"
    cp "$PWD/Fonts/"*.ttf "$APP_BUNDLE/Contents/Resources/Fonts/"
    cp "$PWD/Fonts/OFL.txt" "$APP_BUNDLE/Contents/Resources/Fonts/" 2>/dev/null || true
fi

# Offline Open Bot renderer, license and original loading loop.
mkdir -p "$APP_BUNDLE/Contents/Resources/OpenBotAvatars"
cp "$PWD/Resources/OpenBotAvatars/"{LICENSE,index.html,avatar-catalog.json,open-bot-avatar-live.js} "$APP_BUNDLE/Contents/Resources/OpenBotAvatars/"
cp "$PWD/Resources/Frame 12.mp4" "$PWD/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/"

cat > "$APP_BUNDLE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>$EXECUTABLE</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleDisplayName</key>
    <string>$APP_NAME</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.1</string>
    <key>CFBundleVersion</key>
    <string>2</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
</dict>
</plist>
PLIST

printf 'APPL????' > "$APP_BUNDLE/Contents/PkgInfo"

if ! plutil -lint "$APP_BUNDLE/Contents/Info.plist" >/dev/null; then
    echo "Info.plist is invalid" >&2
    exit 1
fi

# Ad-hoc signature keeps LaunchServices happy for a locally built app.
codesign --force --sign "${SIGNING_IDENTITY:--}" "$APP_BUNDLE"
codesign --verify --strict "$APP_BUNDLE"

if [[ "$PACKAGE" == true ]]; then
    mkdir -p dist
    archive="$PWD/dist/Floating-Pill-macOS-$(uname -m).zip"
    ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$archive"
    echo "▸ Created $archive"
    exit 0
fi

echo "▸ Launching $APP_NAME..."
open "$APP_BUNDLE"

sleep 0.8
if pgrep -x "$EXECUTABLE" >/dev/null; then
    echo "✓ $APP_NAME is running. Look for the floating glass pill near the top of your screen."
else
    echo "$APP_NAME did not stay running. Check Console for details." >&2
    exit 1
fi
