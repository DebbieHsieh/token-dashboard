#!/bin/bash
# 編譯並安裝 Token 用量面板到 ~/Applications（執行：bash build.sh）
set -euo pipefail
cd "$(dirname "$0")"
APP="$HOME/Applications/Token 用量面板.app"
BUILD="$(mktemp -d)"

echo "編譯 Swift…"
# 同時編 Apple 晶片與 Intel 版，再合併成通用版
for ARCH in arm64 x86_64; do
  swiftc -O -target "$ARCH-apple-macos13.0" -o "$BUILD/TokenDashboard-$ARCH" app/TokenDashboard.swift \
    -framework Cocoa -framework WebKit -framework ServiceManagement
done
lipo -create -output "$BUILD/TokenDashboard" "$BUILD/TokenDashboard-arm64" "$BUILD/TokenDashboard-x86_64"

echo "產生圖示…"
qlmanage -t -s 1024 -o "$BUILD" app/icon.svg >/dev/null 2>&1
mkdir -p "$BUILD/icon.iconset"
for s in 16 32 128 256 512; do
  sips -z $s $s "$BUILD/icon.svg.png" --out "$BUILD/icon.iconset/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$BUILD/icon.svg.png" --out "$BUILD/icon.iconset/icon_${s}x${s}@2x.png" >/dev/null
done

echo "組裝 App…"
pkill -f "Token 用量面板.app/Contents/MacOS/TokenDashboard" 2>/dev/null || true
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BUILD/TokenDashboard" "$APP/Contents/MacOS/"
cp app/Info.plist "$APP/Contents/"
cp build_dashboard.py dashboard_template.html "$APP/Contents/Resources/"
iconutil -c icns "$BUILD/icon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
codesign --force --deep -s - "$APP"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP"
rm -rf "$BUILD"
echo "已安裝：$APP"

# bash build.sh --zip：另外打包一份給 GitHub Releases
if [ "${1:-}" = "--zip" ]; then
  VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" app/Info.plist)
  mkdir -p dist
  ZIP="dist/TokenDashboard-v$VERSION-macOS.zip"
  rm -f "$ZIP"
  ditto -c -k --norsrc --noextattr --keepParent "$APP" "$ZIP"
  echo "已打包：$ZIP"
fi
