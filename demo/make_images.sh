#!/bin/bash
# 產生 README 用的示意圖（示範資料）：docs/widgets-*.png、docs/menubar-*.png
set -euo pipefail
cd "$(dirname "$0")/.."
B="$(mktemp -d)"
sed 's/^@main$//' app/Widget/TokenWidget.swift > "$B/Widget.swift"
swiftc -parse-as-library -target "$(uname -m)-apple-macos14.0" -o "$B/render" \
  app/Limits.swift "$B/Widget.swift" demo/render_widgets.swift -framework WidgetKit -framework SwiftUI
mkdir -p docs
for L in zh en; do TOKEN_DASHBOARD_LANG=$L "$B/render" docs; done
rm -rf "$B"
ls docs
