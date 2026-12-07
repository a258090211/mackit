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
      --notes "MacKit v${VERSION} 正式版发布：
- **圆环状电池图标（Status Trio 风格）**：全新 `24×24pt` Retina 矢量双弧圆环电池，顶部 12 点缺口显示电量百分比、左右粗弧顺时针填充（支持充电绿 / 低电量模式黄 / 低电量红）、正中充电闪电、底部 6 点开口显示实时充放电功率（如 `10W`），按实际字符宽度动态计算缺口间距，零重叠更舒展。
- **状态栏双行显示放大优化**：画布升级至 `24pt`，上行标签放大至 `8.8pt` 粗体、下行等宽数值放大至 `12.0pt` 粗体，按 `capHeight` 光学居中对齐，阅读更轻松。"
  fi
fi
