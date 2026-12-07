#!/bin/bash
# 編譯並安裝 Token 用量面板到 ~/Applications（執行：bash build.sh）
set -euo pipefail
cd "$(dirname "$0")"
APP="$HOME/Applications/Token 用量面板.app"
BUILD="$(mktemp -d)"

echo "編譯 Swift…"
# 同時編 Apple 晶片與 Intel 版，再合併成通用版
for ARCH in arm64 x86_64; do
  swiftc -O -parse-as-library -target "$ARCH-apple-macos13.0" -o "$BUILD/TokenDashboard-$ARCH" \
    app/TokenDashboard.swift app/Limits.swift \
    -framework Cocoa -framework WebKit -framework ServiceManagement -framework WidgetKit
  # 桌面小工具（macOS 14 以上）
  swiftc -O -parse-as-library -application-extension -target "$ARCH-apple-macos14.0" -o "$BUILD/TokenWidget-$ARCH" \
    app/Widget/TokenWidget.swift app/Limits.swift -framework WidgetKit -framework SwiftUI \
    -Xlinker -e -Xlinker _NSExtensionMain   # 跟 Xcode 一樣由系統的擴充功能載入器啟動
done
lipo -create -output "$BUILD/TokenDashboard" "$BUILD/TokenDashboard-arm64" "$BUILD/TokenDashboard-x86_64"
lipo -create -output "$BUILD/TokenWidget" "$BUILD/TokenWidget-arm64" "$BUILD/TokenWidget-x86_64"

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
WIDGET="$APP/Contents/PlugIns/TokenWidget.appex"
mkdir -p "$WIDGET/Contents/MacOS"
cp "$BUILD/TokenWidget" "$WIDGET/Contents/MacOS/"
cp app/Widget/Info.plist "$WIDGET/Contents/"

# 補上 Xcode 平常會自動加的平台與 SDK 資訊；小工具服務靠這些判斷要不要載入
SDK_VER=$(xcrun --sdk macosx --show-sdk-version)
SDK_BUILD=$(xcrun --sdk macosx --show-sdk-build-version)
for PL in "$APP/Contents/Info.plist" "$WIDGET/Contents/Info.plist"; do
  plutil -replace CFBundleInfoDictionaryVersion -string 6.0 "$PL"
  plutil -replace CFBundleSupportedPlatforms -json '["MacOSX"]' "$PL"
  plutil -replace DTPlatformName -string macosx "$PL"
  plutil -replace DTPlatformVersion -string "$SDK_VER" "$PL"
  plutil -replace DTPlatformBuild -string "$SDK_BUILD" "$PL"
  plutil -replace DTSDKName -string "macosx$SDK_VER" "$PL"
  plutil -replace DTSDKBuild -string "$SDK_BUILD" "$PL"
  plutil -replace BuildMachineOSBuild -string "$(sw_vers -buildVersion)" "$PL"
done

# 簽名：有 Apple Development 憑證就用（小工具比較穩），沒有就用 ad-hoc
SIGN="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/{print $2; exit}')}"
SIGN="${SIGN:--}"
echo "簽名：$SIGN"
# 先簽小工具（要沙盒權限），再簽外層 App；不用 --deep，以免蓋掉小工具的權限
codesign --force -s "$SIGN" --entitlements app/Widget/TokenWidget.entitlements "$WIDGET"
codesign --force -s "$SIGN" "$APP"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP"
rm -rf "$BUILD"
# 讓系統認得新的小工具
pluginkit -a "$WIDGET" 2>/dev/null || true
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
