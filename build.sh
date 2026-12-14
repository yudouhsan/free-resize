#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
APP_DIR="${SCRIPT_DIR}"
APP_NAME="FreeResize"
BUNDLE_ID="local.appdev.freeresize"

RESOURCES_SRC="${APP_DIR}/Resources"
ICNS_PATH="${RESOURCES_SRC}/AppIcon.icns"
if [[ ! -f "$ICNS_PATH" ]]; then
  echo "🎨 FreeResize アイコンを生成します..."
  mkdir -p "$RESOURCES_SRC"
  TMP_DIR="$(mktemp -d)"
  ICONSET_DIR="${TMP_DIR}/AppIcon.iconset"
  mkdir -p "$ICONSET_DIR"
  BASE_PNG="${TMP_DIR}/base_1024.png"

  swift "${APP_DIR}/scripts/generate_icon.swift" "$BASE_PNG"

  for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$BASE_PNG" --out "${ICONSET_DIR}/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" "$BASE_PNG" --out "${ICONSET_DIR}/icon_${size}x${size}@2x.png" >/dev/null
  done

  iconutil -c icns "$ICONSET_DIR" -o "$ICNS_PATH"
  rm -rf "$TMP_DIR"
fi

"${REPO_ROOT}/.agents/skills/macos-menubar-app/scripts/bundle_app.sh" "$APP_DIR" "$APP_NAME" "$BUNDLE_ID"

APP_BUNDLE="${APP_DIR}/build/${APP_NAME}.app"
cp "$ICNS_PATH" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"

echo "🔏 アイコンを含めて Ad-hoc 再署名を付与します: $APP_BUNDLE"
codesign --force --deep --sign - "$APP_BUNDLE"
echo "✅ 完了: $APP_BUNDLE"
