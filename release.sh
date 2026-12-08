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
- **纯原生 SwiftUI 日历重构**：彻底移除 WebKit 进程开销，支持农历/24节气、法定放假与调休补班离线缓存、周数显示、年月快选、键盘导航与滚轮切月，并新增免辅助功能权限的全局日历热键（默认 Ctrl+Opt+D）。
- **EventKit 日程、会议链接与全屏提醒**：按需同步系统日历与 Apple Reminders，支持日历颜色圆点、过期/全天/日程汇总条、一键入会（Zoom / Meet / Teams / 腾讯会议 / 飞书 / 钉钉等）、会议前 1 分钟全屏防错过提醒以及中英文自然语言快速新建日程。
- **标签化菜单栏自由组合与实时预览**：支持动态日期图标与 15 种中英文标签（含英文短/全月与星期、时间、农历、周数、休/班、下场日程）自由排序、分隔符切换与快捷预设。
- **全局高通透玻璃外观**：全组件（控制中心、日历、系统监控、微启动台、会议全屏提醒）统一接入 6 档通透度与 跟随系统/浅色/暗夜玻璃 外观切换，在控制中心一处管理。"
  fi
fi
