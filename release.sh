#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_BUNDLE="/Applications/MacKit.app"
DIST_DIR="$PROJECT_DIR/dist"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PROJECT_DIR/Info.plist")"
ARCH="$(uname -m)"
ZIP_NAME="MacKit-v${VERSION}-${ARCH}.zip"
DMG_NAME="MacKit-v${VERSION}-${ARCH}.dmg"

echo "==> Building MacKit v${VERSION} (${ARCH})..."
bash "$PROJECT_DIR/build.sh"

echo "==> Packaging release artifacts in $DIST_DIR..."
rm -rf "$DIST_DIR"
mkdir -p "$DIST_DIR"

# 1. ZIP archive (used by in-app auto-updater; ditto preserves code signature & metadata)
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$DIST_DIR/$ZIP_NAME"

# 2. Drag-to-Applications DMG
DMG_STAGE="$DIST_DIR/dmg-stage"
mkdir -p "$DMG_STAGE"
/usr/bin/ditto "$APP_BUNDLE" "$DMG_STAGE/MacKit.app"
ln -s /Applications "$DMG_STAGE/Applications"
hdiutil create -volname "MacKit v${VERSION}" -srcfolder "$DMG_STAGE" -ov -format UDZO "$DIST_DIR/$DMG_NAME" >/dev/null
rm -rf "$DMG_STAGE"

echo "==> Release artifacts ready:"
ls -lh "$DIST_DIR/$ZIP_NAME" "$DIST_DIR/$DMG_NAME"

if [[ "${1:-}" == "--publish" ]]; then
  echo "==> Publishing GitHub Release v${VERSION}..."
  if gh release view "v${VERSION}" >/dev/null 2>&1; then
    gh release upload "v${VERSION}" "$DIST_DIR/$ZIP_NAME" "$DIST_DIR/$DMG_NAME" --clobber
  else
    gh release create "v${VERSION}" "$DIST_DIR/$ZIP_NAME" "$DIST_DIR/$DMG_NAME" \
      --title "MacKit v${VERSION}" \
      --notes "MacKit v${VERSION} 正式版发布：升级防休眠功能，默认启用「防息屏锁屏」（PreventUserIdleDisplaySleep）避免自动锁屏，支持一键切换「仅防系统休眠」模式，并支持「常驻」防休眠重启后自动恢复。"
  fi
fi
