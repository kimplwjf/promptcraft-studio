#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
APP_NAME="PromptCraft Studio"
APP="dist/$APP_NAME.app"
ARCHIVE="${PROMPTCRAFT_ARCHIVE_PATH:-dist/PromptCraft-Studio-macos.zip}"
CHECKSUM="${PROMPTCRAFT_CHECKSUM_PATH:-$ARCHIVE.sha256}"
IDENTITY="${PROMPTCRAFT_SIGNING_IDENTITY:--}"
NOTARIZE="${PROMPTCRAFT_NOTARIZE:-0}"
NOTARY_PROFILE="${PROMPTCRAFT_NOTARY_PROFILE:-}"

./script/build_and_run.sh

if [[ "$IDENTITY" == "-" ]]; then
  codesign --force --sign - "$APP" >/dev/null
  echo "使用 ad-hoc 签名"
else
  codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
  echo "使用 Developer ID 签名：$IDENTITY"
fi

codesign --verify --deep --strict --verbose=2 "$APP"

if [[ "$NOTARIZE" == "1" ]]; then
  if [[ "$IDENTITY" == "-" ]]; then
    echo "公证需要 Developer ID 签名身份" >&2
    exit 2
  fi
  if [[ -z "$NOTARY_PROFILE" ]]; then
    echo "公证需要 PROMPTCRAFT_NOTARY_PROFILE" >&2
    exit 2
  fi
  NOTARY_ARCHIVE="$(mktemp "${TMPDIR:-/tmp}/promptcraft-studio-notarize.XXXXXX.zip")"
  cleanup() { rm -f "$NOTARY_ARCHIVE"; }
  trap cleanup EXIT
  ditto -c -k --keepParent "$APP" "$NOTARY_ARCHIVE"
  xcrun notarytool submit "$NOTARY_ARCHIVE" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$APP"
  xcrun stapler validate "$APP"
fi

if [[ "${PROMPTCRAFT_GATEKEEPER_CHECK:-0}" == "1" ]]; then
  spctl --assess --type execute --verbose=4 "$APP"
fi

mkdir -p "$(dirname "$ARCHIVE")"
rm -f "$ARCHIVE" "$CHECKSUM"
ditto -c -k --keepParent "$APP" "$ARCHIVE"
shasum -a 256 "$ARCHIVE" > "$CHECKSUM"

echo "应用：$PWD/$APP"
echo "压缩包：$PWD/$ARCHIVE"
echo "校验文件：$PWD/$CHECKSUM"
