#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
APP="${PROMPTCRAFT_APP_PATH:-dist/PromptCraft Studio.app}"
ARCHIVE="${PROMPTCRAFT_ARCHIVE_PATH:-dist/PromptCraft-Studio-macos.zip}"
CHECKSUM="${PROMPTCRAFT_CHECKSUM_PATH:-$ARCHIVE.sha256}"

[[ -d "$APP" ]] || { echo "找不到 App：$APP" >&2; exit 1; }
codesign --verify --deep --strict --verbose=2 "$APP"

if [[ -f "$ARCHIVE" && -f "$CHECKSUM" ]]; then
  shasum -a 256 -c "$CHECKSUM"
fi

BUNDLE_ID="$(plutil -extract CFBundleIdentifier raw "$APP/Contents/Info.plist")"
VERSION="$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")"
BUILD="$(plutil -extract CFBundleVersion raw "$APP/Contents/Info.plist")"

[[ "$BUNDLE_ID" == "com.kim.promptcraft.studio" ]] || { echo "Bundle ID 不匹配：$BUNDLE_ID" >&2; exit 1; }
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "版本号无效：$VERSION" >&2; exit 1; }
[[ "$BUILD" =~ ^[0-9]+$ ]] || { echo "构建号无效：$BUILD" >&2; exit 1; }

if [[ "${PROMPTCRAFT_GATEKEEPER_CHECK:-0}" == "1" ]]; then
  spctl --assess --type execute --verbose=4 "$APP"
fi

echo "发布验收通过：$VERSION ($BUILD)"
