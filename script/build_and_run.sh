#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
APP_NAME="PromptCraft Studio"
PRODUCT="PromptMythmaker"
DIST="$PWD/dist"
BUILD="$PWD/.build/release"
APP="$DIST/$APP_NAME.app"
mkdir -p "$PWD/.build/ModuleCache" "$PWD/.build/clang"
export SWIFT_MODULECACHE_PATH="$PWD/.build/ModuleCache"
export CLANG_MODULE_CACHE_PATH="$PWD/.build/clang"
pkill -x "$PRODUCT" 2>/dev/null || true
swift test
swift build -c release
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BUILD/$PRODUCT" "$APP/Contents/MacOS/$PRODUCT"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleExecutable</key><string>$PRODUCT</string>
<key>CFBundleIdentifier</key><string>com.kim.promptmythmaker.upgrade</string>
<key>CFBundleName</key><string>$APP_NAME</string>
<key>CFBundleDisplayName</key><string>$APP_NAME</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
codesign --force --sign - "$APP" >/dev/null
if [[ "${1:-}" == "--verify" ]]; then
  /usr/bin/open -n "$APP"
  sleep 1
  pgrep -x "$PRODUCT" >/dev/null
  echo "$APP"
else
  echo "$APP"
fi
