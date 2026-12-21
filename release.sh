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
- **全新通透毛玻璃 UI 与交互重构**：参考 Status Trio 克制单色玻璃美学，全面统一自适应卡片表面、悬停反馈与跟随系统主题色的激活态；重做一级胶囊滑动导航栏与轻量化二级下划线导航，配合顶部锚定平滑高度自适应，彻底消除切页闪烁与回弹。
- **全新状态栏控制中心图标**：自绘 18×18 Retina 矢量模板图标（磁贴 + 滑块组合），自动适配浅/深色菜单栏，并在防休眠开启时实时点亮状态指示。
- **系统监控视觉升级**：采用底部开口马蹄形四环仪表条（CPU / GPU / RAM / SSD）、单行单色信息栏、三联电池功耗流卡片（充电器输入 / 电池充放 / 整机功耗）与按需展开平滑面积趋势图。
- **显示器增强与极细滑块**：新增深色/夜览/原彩快捷磁贴、XDR/HDR 超亮模式、外接屏 DDC 音量/输入源切换与 HiDPI 平滑缩放，全部调光/音量/通透度统一为 4pt 极细滑条。
- **日历全量农历与天气预报**：月历面板支持 Apple 风格天气预报与菜单栏天气图标，每个日期格始终完整展示农历、节气（蓝）与传统节日（橙），事件圆点独立呈现不遮挡。
- **精简聚焦**：移除全局快捷键与微启动台，聚焦核心菜单栏硬件控制、系统监控、鼠标增强、Mole 与日历天气体验。"
  fi
fi
