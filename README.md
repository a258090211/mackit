# MacKit

极简、纯原生 Swift 编写的 macOS 菜单栏四合一效率工具（Apple Silicon），将日常高频系统开关、中国大陆节假日月历、系统状态监控与风扇控制、外接鼠标增强收敛为单个轻量进程。

## 功能一览

### 1. 快捷控制中心（菜单栏开关图标）
- **防休眠（防息屏锁屏 / 仅防系统休眠）**：基于原生 IOKit `IOPMAssertion`，默认启用「防息屏锁屏」（`PreventUserIdleDisplaySleep`）防止自动息屏与锁屏，支持一键切换「仅防系统休眠」，提供常驻（重启自动恢复）及 `30m / 1h / 2h` 定时。
- **多显示器亮度、DDC 音量/输入源、XDR 超亮与 HiDPI**：
  - 内建屏：基于 `DisplayServices` 实时调节 `0%–100%`；支持 XDR/HDR 屏幕零待机 GPU 开销的 **超亮模式（EDR Headroom）**，可突破 100% SDR 亮度上限。
  - 外接屏：优先使用内置纯 Swift 原生 Apple Silicon `IOAVService` DDC/CI 硬件控制（无需安装 `m1ddc`），支持亮度、音量/静音与输入源（DP/HDMI/USB-C 等）一键切换；不支持 DDC 的外接屏自动回退为同进程穿透遮罩调光（`15%–100%`，不影响截屏）。
  - 菜单栏控制中心图标支持**直接滚动滚轮**快速微调主屏亮度；支持外接屏实时分辨率切换与 HiDPI 平滑缩放配置一键注入/还原。
- **系统视觉快捷开关**：一键切换深色模式、夜览（Night Shift）与原彩显示（True Tone），零额外权限。
- **键盘背光实时滑块**：基于 `CoreBrightness` 动态获取硬件键盘 ID，支持一键开关、滑块无级调节及「自动」恢复系统环境光调节。
- **Finder 常用切换**：一键隐藏/显示桌面图标、显示/隐藏系统隐藏文件。
- **屏幕清洁模式**：全屏纯黑覆盖所有显示器、隐藏光标并屏蔽常规键鼠误触，连按 3 次 `Esc` 或按 `⌘Q` 退出。
- **全局快捷键（免辅助功能权限）**：基于原生 Carbon `RegisterEventHotKey`，无需授予辅助功能权限即可一键开启/切换「微启动台」「防休眠」「屏幕清洁」全局热键，并内置冲突检测与防连发门控。

### 2. 中国大陆节假日月历（菜单栏日期图标）
- 菜单栏常显 `MM/DD 周X`，遇法定放假或调休补班自动追加 `休` / `班` 标识。
- 原生毛玻璃不可拖动弹窗，顶部内置 `今天` / `‹` / `›` 翻月按钮（点击不关闭弹窗），自动适配深浅色模式。
- 日期下方圆点标识：🟢 绿点为法定放假，🔴 红点为调休补班；底部展示选中日期详情及当月/近期节假日倒计时。
- 节假日数据源采用 [`NateScarlet/holiday-cn`](https://github.com/NateScarlet/holiday-cn)，自动缓存至 `~/.config/swiftbar-switch/holidays_<year>.json`，离线可用且跨年自动更新。
- 右键点击菜单栏日期可快速打开系统日历或手动刷新节假日数据。

### 3. 系统状态监控、电池详情与风扇/电源控制（菜单栏实时指标）
- **零子进程原生采集与低功耗调度**：`host_processor_info`（CPU）、`HOST_VM_INFO64`（内存）、`IOHIDEventSystem` / `AppleSMC`（芯片温度与风扇转速）、`IOAccelerator`（GPU）、APFS 磁盘空间、`getifaddrs`（实时网速）；后台串行队列采样、息屏/休眠自动暂停，并通过 `DispatchSourceMemoryPressure` 零轮询监听内存压力告警。
- **状态栏实时展示**：支持「双行紧凑」与「单行」两种样式，按需勾选 `CPU / 内存 / 温度 / 风扇 / 电池 / GPU / 磁盘 / 网速`，高负载自动橙/红预警，手动风扇显示橙色 `M` 标识。
- **电池深度信息与电源模式**：展示电池健康度、循环次数、适配器输入与整机估算功耗，支持复用 `mackit-fan-ctl` 切换「低电量 / 自动 / 高功率」电源模式（无风扇机型亦可用）。
- **风扇转速控制**：左键弹窗支持 5 档预设（自动 / 静音 2000 / 均衡 3500 / 强冷 5200 / 全速）+ 自定义 RPM 滑块 + 一次性免密授权（内置 `mackit-fan-ctl`，并自动兼容已授权的 `/usr/local/bin/pock-fan-ctl`）；右键状态栏指标可直接快捷切换风扇档位。

### 4. 外接鼠标增强（控制中心「鼠标增强」标签页）
仅作用于外接离散滚轮鼠标，不影响 MacBook 触控板，在控制中心顶部切换至 **「鼠标增强」** 标签页即可实时配置：
- **滚动**：总开关、反转方向（自然滚动）、默认精细滚动、平滑滚动（关闭 / 标准 / 高平滑，120Hz 插值）、滚动速度（慢 / 系统 / 快 / 自定义倍率）、4 组修饰键 + 滚轮（横向 / 精细 / 缩放 / 极速）。
- **按键映射**：独立配置中键（Button 3）、侧键 4、侧键 5 的「单击动作」与「按住 + 滚轮动作」（支持绑定**微启动台**、罗技 HID++ 2.0 侧键按住转发及原生 `DockSwipe` 跟手切换桌面空间）。
- **指针**：系统默认加速度开关、自定义加速度与灵敏度滑块。
- **微启动台（Mini Launchpad）**：轻量原生毛玻璃居中浮窗，支持中英文/拼音/首字母即时搜索、全部/常用视图切换、右键置顶与应用目录自动扫描，可通过鼠标增强按键或控制中心底部快捷入口一键呼出/收起。

### 5. Mole 清理与优化（控制中心「Mole」标签页）
- 在控制中心顶部切换至 **「Mole」** 标签页即可图形化操作已安装的 [Mole](https://mole.fit) CLI（`mo`）：提供「深度清理 / 系统优化 / 完全卸载 / 磁盘分析 / 项目瘦身 / 安装包清理 / 架构瘦身 / 健康监控」一键触发卡片。
- 内嵌安全试运行控制台（`--dry-run` 实时流式预览，不修改文件）、`mo history --json` 清理历史面板、白名单与 Touch ID 配置快捷入口及交互终端偏好选择。

---

## 目录结构

```text
/Users/lyx/Project/mackit/
├── Info.plist                     # 应用元数据（CFBundleIdentifier、CFBundleIconFile、版本号）
├── build.sh                       # 一键编译、代码签名、LaunchServices 注册与重启脚本
├── release.sh                     # 正式版打包脚本（生成 .zip/.dmg，支持 --publish 发布 Release）
├── README.md                      # 项目文档
├── Resources/
│   └── AppIcon.icns               # 原生 macOS 高清应用图标
├── Helper/
│   └── mackit-fan-ctl.swift       # 独立 AppleSMC 风扇控制 CLI（Apple Silicon & Intel）
└── src/
    ├── main.swift                 # 应用入口、单实例锁与各菜单栏模块编排
    ├── SingleInstanceGuard.swift  # 基于 Bundle ID 隔离的 flock 单实例互斥锁
    ├── PanelDesignSystem.swift    # 统一面板设计系统（自适应玻璃卡片、极细滑块、仪表环、一/二级滑动导航）
    ├── NativeDDC.swift            # 纯 Swift 原生 Apple Silicon IOAVService DDC/CI 引擎（亮度/音量/静音/输入源）
    ├── DisplayEnhancements.swift  # 系统视觉开关（深色/夜览/原彩）、XDR 超亮 EDR 引擎、HiDPI 缩放与分辨率切换
    ├── HardwareControl.swift      # IOKit 防休眠、多屏亮度/DDC/遮罩调光、键盘背光、Finder 开关、屏幕清洁模式
    ├── LogitechButtonDiverter.swift # 罗技 HID++ 2.0 侧键转发器（支持按住侧键 + 滚轮）
    ├── DockSwipeSimulator.swift   # 原生 DockSwipe 三指横滑手势模拟器（跟手切换桌面空间）
    ├── MouseFixEngine.swift       # CGEventTap 鼠标滚轮平滑/反转、按键映射、指针加速度引擎
    ├── MouseSettingsWindow.swift  # 控制中心内嵌鼠标增强设置视图
    ├── SystemMonitor.swift        # 后台串行原生采集、内存压力事件源、电池深度信息与风扇/电源控制器
    ├── SystemStatusPopover.swift  # 菜单栏实时状态栏视图与监控/电源/风扇控制弹窗
    ├── UpdateManager.swift        # GitHub Releases 自动更新（多镜像源回退 + 全屏免打扰）
    ├── CalendarPopover.swift      # 中国节假日/全量农历/天气预报毛玻璃交互月历弹窗（跟随系统主题色）
    ├── MolePopover.swift          # Mole CLI 图形化状态栏菜单（内嵌 dry-run 预览、历史记录、终端联动）
    └── ControlCenterPopover.swift # 原生 SwiftUI 控制中心弹窗、自绘矢量状态栏图标与滚轮调亮度
```

---

## 环境与构建

### 依赖要求
- macOS 13.0+（推荐 Apple Silicon）
- Xcode Command Line Tools（提供 `swiftc` 与 `codesign`）
- 可选：`brew install m1ddc`（用于支持 DDC/CI 的外接显示器硬件亮度调节）

### 一键编译与重启
```bash
cd /Users/lyx/Project/mackit
./build.sh
```

`build.sh` 会自动完成：
1. 使用 `swiftc -O` 编译全部源码到 `/Applications/MacKit.app/Contents/MacOS/MacKit`。
2. 优先使用钥匙串中的本地签名证书（`aerospace-codesign-certificate`）签名，保证每次重编译后辅助功能权限不失效（若无该证书则回退为 ad-hoc 签名）。
3. 调用 `lsregister` 注册应用包，并通过 LaunchAgent（`~/Library/LaunchAgents/com.local.mackit.plist`）重启生效。

---

## 权限说明

- **辅助功能（Accessibility）**：仅「鼠标增强」模块需要，用于监听并处理外接鼠标滚轮与侧键事件。在控制中心点击 **「前往授权」** 并在「系统设置 → 隐私与安全性 → 辅助功能」中勾选 `MacKit` 后，3 秒内自动生效，无需重启。
- 其余模块（防休眠、亮度、键盘背光、日历、菜单栏折叠、屏幕清洁）均**不需要**录屏或辅助功能权限。

---

## 卸载

```bash
launchctl bootout "gui/$(id -u)/com.local.mackit" 2>/dev/null || true
rm -f ~/Library/LaunchAgents/com.local.mackit.plist
rm -rf /Applications/MacKit.app
defaults delete com.local.mackit 2>/dev/null || true
```
