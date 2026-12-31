#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
APP_NAME="PromptCraft Studio"
PRODUCT="PromptMythmaker"
DIST="$PWD/dist"
APP="$DIST/$APP_NAME.app"
VERSION="${PROMPTCRAFT_VERSION:-0.1.0}"
BUILD_NUMBER="${PROMPTCRAFT_BUILD_NUMBER:-1}"
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ || ! "$BUILD_NUMBER" =~ ^[0-9]+$ ]]; then
  echo "PROMPTCRAFT_VERSION must be semver and PROMPTCRAFT_BUILD_NUMBER must be numeric" >&2
  exit 2
fi
if [[ -n "${PROMPTCRAFT_SCRATCH_PATH:-}" ]]; then
  SCRATCH="$PROMPTCRAFT_SCRATCH_PATH"
  OWN_SCRATCH=0
  mkdir -p "$SCRATCH"
else
  SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/promptcraft-studio-build.XXXXXX")"
  OWN_SCRATCH=1
fi
cleanup() {
  if [[ "$OWN_SCRATCH" -eq 1 ]]; then
    rm -rf "$SCRATCH"
  fi
}
trap cleanup EXIT
BUILD="$SCRATCH/release"
pkill -x "$PRODUCT" 2>/dev/null || true
swift test --scratch-path "$SCRATCH"
swift build -c release --scratch-path "$SCRATCH"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BUILD/$PRODUCT" "$APP/Contents/MacOS/$PRODUCT"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleExecutable</key><string>$PRODUCT</string>
<key>CFBundleIdentifier</key><string>com.kim.promptcraft.studio</string>
<key>CFBundleName</key><string>$APP_NAME</string>
<key>CFBundleDisplayName</key><string>$APP_NAME</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSMicrophoneUsageDescription</key><string>PromptCraft Studio 使用麦克风把你的口述需求转换为文字。</string>
<key>NSSpeechRecognitionUsageDescription</key><string>PromptCraft Studio 使用语音识别把你的口述需求转换为文字。</string>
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
