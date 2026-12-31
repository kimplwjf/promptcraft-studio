#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
SOURCE_APP="${PROMPTCRAFT_APP_PATH:-dist/PromptCraft Studio.app}"
INSTALL_DIR="${PROMPTCRAFT_INSTALL_DIR:-$HOME/Applications}"
DESTINATION="$INSTALL_DIR/PromptCraft Studio.app"

[[ -d "$SOURCE_APP" ]] || { echo "找不到待安装的 App：$SOURCE_APP" >&2; exit 1; }
mkdir -p "$INSTALL_DIR"
rm -rf "$DESTINATION"
ditto "$SOURCE_APP" "$DESTINATION"
codesign --verify --deep --strict --verbose=2 "$DESTINATION"

echo "已安装：$DESTINATION"
