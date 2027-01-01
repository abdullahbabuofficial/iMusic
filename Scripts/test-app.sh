#!/bin/bash
# Builds and tests the app. Mac only. Usage: Scripts/test-app.sh ["iPhone 17"]
set -euo pipefail
cd "$(dirname "$0")/.."
DEVICE="${1:-iPhone 17}"

# Layout must follow the space available, never the device (docs/PLAN.md).
if grep -rnE 'UIScreen\.main|userInterfaceIdiom|UIDevice\.current\.orientation' App Core Features DesignSystem; then
  echo "Use size classes and measured sizes instead." >&2; exit 1
fi
swift test --package-path Packages/iMusicCore
xcodegen generate
rm -rf build/App.xcresult
xcodebuild test -project iMusic.xcodeproj -scheme iMusic \
  -destination "platform=iOS Simulator,name=$DEVICE" \
  -derivedDataPath build/DerivedData -resultBundlePath build/App.xcresult \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=-
