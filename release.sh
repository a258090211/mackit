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
- **原生 Apple Silicon DDC/CI**：内置纯 Swift IOAVService 硬件调光引擎，免安装 m1ddc 即可零子进程调节外接显示器亮度（支持热插拔刷新与软件遮罩回退）。
- **状态栏图形化电池与指标排序**：升级 2x/3x Retina 矢量内嵌数字大号电池图标，支持在监控弹窗内自定义状态栏指标从左到右的显示顺序。
- **高透磨砂玻璃面板**：控制中心、系统监控与节假日日历统一升级为无尖角圆角磨砂玻璃浮窗，搭配玻璃高光描边。
- **免辅助功能全局快捷键**：基于 Carbon RegisterEventHotKey，无需辅助功能权限即可绑定微启动台、防休眠与屏幕清洁热键。
- **监控低功耗与电源模式**：后台串行采样、息屏自动暂停、零轮询内存压力监听、电池健康度/循环次数/整机功耗展示，并扩展 mackit-fan-ctl 支持低电量/自动/高功率切换。
- **Mole 一键安装与升级**：未安装 Mole 时支持弹窗内一键安装（自动适配 Homebrew 或官方脚本），已安装支持自动/手动检查更新与一键升级。
- **稳定性与体验优化**：新增基于 Bundle ID 隔离的 flock 单实例锁、控制中心状态栏滚轮调亮度，以及自动更新多镜像源回退与全屏免打扰。"
  fi
fi
