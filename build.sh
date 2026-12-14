#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="FreeResize"
BUNDLE_ID="local.appdev.freeresize"

RESOURCES_SRC="${SCRIPT_DIR}/Resources"
ICNS_PATH="${RESOURCES_SRC}/AppIcon.icns"
if [[ ! -f "$ICNS_PATH" ]]; then
  echo "🎨 FreeResize アイコンを生成しています..."
  mkdir -p "$RESOURCES_SRC"
  TMP_DIR="$(mktemp -d)"
  trap 'rm -rf "$TMP_DIR"' EXIT
  ICONSET_DIR="${TMP_DIR}/AppIcon.iconset"
  mkdir -p "$ICONSET_DIR"
  BASE_PNG="${TMP_DIR}/base_1024.png"

  swift "${SCRIPT_DIR}/scripts/generate_icon.swift" "$BASE_PNG"

  for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$BASE_PNG" --out "${ICONSET_DIR}/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" "$BASE_PNG" --out "${ICONSET_DIR}/icon_${size}x${size}@2x.png" >/dev/null
  done

  iconutil -c icns "$ICONSET_DIR" -o "$ICNS_PATH"
fi

echo "🔨 Release ビルドを実行しています..."
(cd "$SCRIPT_DIR" && swift build -c release)
BIN_PATH="$(cd "$SCRIPT_DIR" && swift build -c release --show-bin-path)"
EXECUTABLE_SRC="${BIN_PATH}/${APP_NAME}"

APP_BUNDLE="${SCRIPT_DIR}/build/${APP_NAME}.app"
rm -rf "$APP_BUNDLE"
mkdir -p "${APP_BUNDLE}/Contents/MacOS" "${APP_BUNDLE}/Contents/Resources"

cp "$EXECUTABLE_SRC" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
chmod +x "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
cp "${SCRIPT_DIR}/Info.plist" "${APP_BUNDLE}/Contents/Info.plist"
cp "$ICNS_PATH" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "${APP_BUNDLE}/Contents/PkgInfo"

echo "🔏 Ad-hoc 署名を付与しています: $APP_BUNDLE"
codesign --force --deep --sign - --identifier "$BUNDLE_ID" "$APP_BUNDLE"
echo "✅ 完了: $APP_BUNDLE"
