import Cocoa
import SwiftUI

enum ControlCenterTab: Int, CaseIterable, Identifiable {
    case controlCenter = 0
    case mouse = 1
    case mole = 2

    var id: Int { rawValue }
    var label: String {
        switch self {
        case .controlCenter: return "控制中心"
        case .mouse: return "鼠标增强"
        case .mole: return "Mole"
        }
    }
}

final class ControlCenterModel: ObservableObject {
    @Published var isCaffeinateOn: Bool = false
    @Published var caffeinateLabel: String = ""
    @Published var preventDisplaySleep: Bool = true
    @Published var desktopIconsVisible: Bool = true
    @Published var hiddenFilesVisible: Bool = false
    @Published var displays: [DisplayEntry] = []
    @Published var kbdAvailable: Bool = false
    @Published var kbdBrightness: Double = 0
    @Published var selectedTab: ControlCenterTab = .controlCenter

    func refresh() {
        let hw = HardwareControl.shared
        isCaffeinateOn = hw.isCaffeinateOn
        caffeinateLabel = hw.caffeinateRemainingLabel
        preventDisplaySleep = hw.preventDisplaySleep
        desktopIconsVisible = hw.isDesktopIconsVisible()
        hiddenFilesVisible = hw.isHiddenFilesVisible()
        displays = hw.listDisplays()

        if let kbd = hw.kbdGet() {
            kbdAvailable = true
            kbdBrightness = kbd
        } else {
            kbdAvailable = false
        }

        hw.probeExternalDDCAsync { [weak self] in
            self?.displays = hw.listDisplays()
        }
    }
}

struct ControlCenterView: View {
    @ObservedObject var model: ControlCenterModel
    @ObservedObject var updater = UpdateManager.shared
    @ObservedObject var hotKeys = GlobalHotKeyManager.shared
    @ObservedObject var glassSettings = GlassMaterialSettings.shared
    @State private var showHotKeysDrawer = false
    @State private var showGlassDrawer = false
    var onClosePopover: () -> Void
    var onSizeMayChange: () -> Void = {}

    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        VStack(spacing: 10) {
            Picker("", selection: $model.selectedTab) {
                ForEach(ControlCenterTab.allCases) { tab in
                    Text(tab.label).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .controlSize(.regular)
            .labelsHidden()

            switch model.selectedTab {
            case .controlCenter:
                mainControlCenterBody
            case .mouse:
                MouseSettingsInlineView(
                    onClosePopover: onClosePopover,
                    onSizeMayChange: onSizeMayChange
                )
            case .mole:
                MolePopoverView(
                    model: MoleModel.shared,
                    onClosePopover: onClosePopover,
                    onSizeMayChange: onSizeMayChange
                )
            }
        }
        .padding(14)
        .frame(width: 332)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: model.selectedTab) { _ in
            DispatchQueue.main.async { onSizeMayChange() }
        }
    }

    private var mainControlCenterBody: some View {
        VStack(spacing: 10) {
            // 1. Quick Switches Grid (2x2 eager layout so NSPopover height is always deterministic)
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    switchTile(
                        icon: model.isCaffeinateOn ? "cup.and.saucer.fill" : "cup.and.saucer",
                        title: "防休眠",
                        subtitle: model.isCaffeinateOn
                            ? "\(model.preventDisplaySleep ? "防锁屏" : "允许息屏")·\(model.caffeinateLabel)"
                            : (model.preventDisplaySleep ? "防息屏锁屏" : "仅防系统休眠"),
                        active: model.isCaffeinateOn,
                        tint: .orange
                    ) {
                        HardwareControl.shared.toggleCaffeinate()
                        model.refresh()
                    }

                    switchTile(
                        icon: model.desktopIconsVisible ? "macwindow" : "eye.slash.fill",
                        title: "桌面图标",
                        subtitle: model.desktopIconsVisible ? "显示中" : "已隐藏",
                        active: !model.desktopIconsVisible,
                        tint: .blue
                    ) {
                        _ = HardwareControl.shared.toggleDesktopIcons()
                        model.refresh()
                    }
                }

                HStack(spacing: 8) {
                    switchTile(
                        icon: model.hiddenFilesVisible ? "doc.text.magnifyingglass" : "doc",
                        title: "隐藏文件",
                        subtitle: model.hiddenFilesVisible ? "显示中" : "已隐藏",
                        active: model.hiddenFilesVisible,
                        tint: .purple
                    ) {
                        _ = HardwareControl.shared.toggleHiddenFiles()
                        model.refresh()
                    }

                    switchTile(
                        icon: "sparkles",
                        title: "屏幕清洁",
                        subtitle: "连按3次Esc退出",
                        active: false,
                        tint: .teal
                    ) {
                        onClosePopover()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                            HardwareControl.shared.startCleanMode()
                        }
                    }
                }
            }

            // Caffeinate quick timer & mode pills
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Text("防休眠定时")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                    Spacer()
                    ForEach([("常驻", 0), ("30m", 1800), ("1h", 3600), ("2h", 7200)], id: \.0) { item in
                        Button(item.0) {
                            HardwareControl.shared.startCaffeinate(seconds: item.1)
                            model.refresh()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: 5)
                                .fill(model.isCaffeinateOn && model.caffeinateLabel == item.0
                                      ? Color.orange.opacity(0.22)
                                      : Color.primary.opacity(0.06))
                        )
                        .foregroundColor(model.isCaffeinateOn && model.caffeinateLabel == item.0 ? .orange : .primary)
                    }
                }

                HStack(spacing: 6) {
                    Text("防休眠模式")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                    Spacer()
                    ForEach([("防息屏锁屏", true), ("仅防系统休眠", false)], id: \.0) { mode in
                        Button(mode.0) {
                            HardwareControl.shared.preventDisplaySleep = mode.1
                            model.refresh()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .medium))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(
                            RoundedRectangle(cornerRadius: 5)
                                .fill(model.preventDisplaySleep == mode.1
                                      ? Color.orange.opacity(0.2)
                                      : Color.primary.opacity(0.06))
                        )
                        .foregroundColor(model.preventDisplaySleep == mode.1 ? .orange : .secondary)
                    }
                }
            }
            .padding(.horizontal, 2)

            // 2. Display Brightness Sliders
            VStack(alignment: .leading, spacing: 8) {
                ForEach($model.displays) { $entry in
                    VStack(spacing: 4) {
                        HStack(spacing: 6) {
                            Image(systemName: entry.isBuiltin ? "laptopcomputer" : "display")
                                .font(.system(size: 11.5))
                                .foregroundColor(.secondary)
                                .frame(width: 15)
                            Text(entry.name)
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                            if !entry.isBuiltin {
                                Text(entry.usesDDC ? "DDC" : "软件")
                                    .font(.system(size: 10))
                                    .foregroundColor(.secondary)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(Color.primary.opacity(0.06))
                                    .cornerRadius(4)
                            }
                            Spacer()
                            Text("\(Int(entry.brightness.rounded()))%")
                                .font(.system(size: 11.5, weight: .medium))
                                .monospacedDigit()
                                .foregroundColor(.secondary)
                        }
                        HStack(spacing: 6) {
                            Image(systemName: "sun.min")
                                .font(.system(size: 10))
                                .foregroundColor(.secondary)
                            Slider(
                                value: Binding(
                                    get: { entry.brightness },
                                    set: { newVal in
                                        entry.brightness = newVal
                                        HardwareControl.shared.setDisplayBrightness(entry, percent: newVal)
                                    }
                                ),
                                in: (entry.isBuiltin || entry.usesDDC) ? 0...100 : 15...100
                            )
                            .controlSize(.small)
                            Image(systemName: "sun.max")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))

            // 3. Keyboard Backlight Slider
            if model.kbdAvailable {
                VStack(spacing: 5) {
                    HStack(spacing: 6) {
                        Button {
                            model.kbdBrightness = HardwareControl.shared.kbdToggle()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: model.kbdBrightness > 0 ? "light.max" : "light.min")
                                    .font(.system(size: 12))
                                    .foregroundColor(model.kbdBrightness > 0 ? .accentColor : .secondary)
                                Text("键盘背光")
                                    .font(.system(size: 12, weight: .medium))
                            }
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        Button("自动") {
                            HardwareControl.shared.kbdSetAuto(true)
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                model.refresh()
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.06))
                        .cornerRadius(4)
                        .foregroundColor(.secondary)

                        Text("\(Int(model.kbdBrightness.rounded()))%")
                            .font(.system(size: 11.5, weight: .medium))
                            .monospacedDigit()
                            .foregroundColor(.secondary)
                            .frame(width: 34, alignment: .trailing)
                    }

                    Slider(
                        value: Binding(
                            get: { model.kbdBrightness },
                            set: { newVal in
                                model.kbdBrightness = newVal
                                HardwareControl.shared.kbdSet(newVal)
                            }
                        ),
                        in: 0...100
                    )
                    .controlSize(.small)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
            }

            // 3.5 Global Hotkeys Drawer (Zero Accessibility permission)
            VStack(spacing: 6) {
                Button {
                    showHotKeysDrawer.toggle()
                    DispatchQueue.main.async { onSizeMayChange() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "command")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                        Text("全局快捷键（免辅助功能权限）")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(.primary)
                        Spacer()
                        Image(systemName: showHotKeysDrawer ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.secondary)
                    }
                }
                .buttonStyle(.plain)

                if showHotKeysDrawer {
                    VStack(spacing: 6) {
                        ForEach(GlobalHotKeyAction.allCases) { action in
                            let binding = hotKeys.config.binding(for: action)
                            HStack(spacing: 6) {
                                Toggle(action.title, isOn: Binding(
                                    get: { binding.enabled },
                                    set: { hotKeys.setEnabled($0, for: action) }
                                ))
                                .toggleStyle(.switch)
                                .controlSize(.mini)
                                .font(.system(size: 11))

                                Spacer()

                                if let err = hotKeys.conflicts[action] {
                                    Text(err)
                                        .font(.system(size: 9.5))
                                        .foregroundColor(.orange)
                                }

                                Picker("", selection: Binding(
                                    get: { binding.combo },
                                    set: { hotKeys.setCombo($0, for: action) }
                                )) {
                                    ForEach(action.presetCombos, id: \.self) { combo in
                                        Text(combo.displayLabel).tag(combo)
                                    }
                                }
                                .pickerStyle(.menu)
                                .controlSize(.mini)
                                .labelsHidden()
                                .frame(width: 78)
                            }
                        }
                    }
                    .padding(.top, 2)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))

            // 3.6 Global Liquid Glass Appearance Drawer
            VStack(spacing: 6) {
                Button {
                    showGlassDrawer.toggle()
                    DispatchQueue.main.async { onSizeMayChange() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles.rectangle.stack")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                        Text("全局液态玻璃外观")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(.primary)
                        Spacer()
                        Text("\(glassSettings.appearanceMode.title) · \(glassSettings.levelName)")
                            .font(.system(size: 10))
                            .foregroundColor(.secondary)
                        Image(systemName: showGlassDrawer ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.secondary)
                    }
                }
                .buttonStyle(.plain)

                if showGlassDrawer {
                    VStack(spacing: 8) {
                        Picker("", selection: $glassSettings.appearanceMode) {
                            ForEach(GlassAppearanceMode.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .controlSize(.small)
                        .labelsHidden()

                        HStack(spacing: 8) {
                            Image(systemName: "square.fill")
                                .font(.system(size: 9.5))
                                .foregroundColor(.secondary)
                            Slider(
                                value: Binding(
                                    get: { Double(glassSettings.level) },
                                    set: { glassSettings.level = Int($0.rounded()) }
                                ),
                                in: 0...5,
                                step: 1
                            )
                            Image(systemName: "square.dashed")
                                .font(.system(size: 9.5))
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.top, 2)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))

            // 4. Footer: Version / Auto-Update, Mini Launchpad & Quit
            HStack(spacing: 8) {
                switch updater.state {
                case .checking:
                    HStack(spacing: 4) {
                        ProgressView().controlSize(.mini)
                        Text("正在检查更新…")
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                    }
                case .upToDate:
                    Text("v\(updater.currentVersion) 已是最新")
                        .font(.system(size: 10.5))
                        .foregroundColor(.green)
                case let .available(version, _, _):
                    Button("更新至 v\(version)") {
                        updater.installAvailableUpdate()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Color.accentColor.opacity(0.2))
                    .foregroundColor(.accentColor)
                    .cornerRadius(5)
                case .downloading:
                    HStack(spacing: 4) {
                        ProgressView().controlSize(.mini)
                        Text("正在下载更新…")
                            .font(.system(size: 10.5))
                            .foregroundColor(.accentColor)
                    }
                case .installing:
                    Text("正在安装并重启…")
                        .font(.system(size: 10.5))
                        .foregroundColor(.accentColor)
                case let .failed(msg):
                    Button(msg) {
                        updater.checkForUpdates(manual: true)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10))
                    .foregroundColor(.orange)
                    .lineLimit(1)
                case .idle:
                    Button("v\(updater.currentVersion) · 检查更新") {
                        updater.checkForUpdates(manual: true)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
                }

                Spacer()

                Button {
                    onClosePopover()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        MiniLaunchpadController.shared.toggle()
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "square.grid.3x3")
                            .font(.system(size: 10))
                        Text("微启动台")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Color.primary.opacity(0.07))
                    .cornerRadius(5)
                }
                .buttonStyle(.plain)

                Button("退出") {
                    HardwareControl.shared.stopCaffeinate(clearPersistence: false)
                    MouseFixEngine.shared.stop()
                    LogitechButtonDiverter.shared.restoreNativeBehavior()
                    NSApp.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundColor(.secondary)
            }
            .padding(.horizontal, 2)
        }
    }

    private func switchTile(
        icon: String,
        title: String,
        subtitle: String,
        active: Bool,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(active ? tint : Color.primary.opacity(0.08))
                        .frame(width: 28, height: 28)
                    Image(systemName: icon)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(active ? .white : .primary)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.primary)
                    Text(subtitle)
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(active ? tint.opacity(0.14) : Color.primary.opacity(0.05))
            )
        }
        .buttonStyle(.plain)
    }
}

final class ControlCenterMenuController: NSObject {
    private let statusItem: NSStatusItem
    private let panel: GlassPopoverPanel
    private let hosting: NSHostingController<ControlCenterView>
    private let model = ControlCenterModel()
    private var scrollMonitor: Any?
    var onWillOpen: (() -> Void)?

    override init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = "com.local.mackit.controlcenter"

        // Temporary placeholder; replaced right after super.init()
        hosting = NSHostingController(rootView: ControlCenterView(model: model, onClosePopover: {}))
        panel = GlassPopoverPanel(contentViewController: hosting)

        super.init()

        model.refresh()
        hosting.rootView = ControlCenterView(
            model: model,
            onClosePopover: { [weak self] in self?.closePopover() },
            onSizeMayChange: { [weak self] in self?.updatePopoverSize() }
        )
        updatePopoverSize()

        if let btn = statusItem.button {
            btn.target = self
            btn.action = #selector(handleClick)
            btn.sendAction(on: [.leftMouseDown])
            btn.toolTip = "MacKit 控制中心（滚轮可快速调节主屏亮度）"
        }

        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, let btnWin = self.statusItem.button?.window, event.window === btnWin else {
                return event
            }
            let dy = event.scrollingDeltaY
            if abs(dy) > 0.1 {
                let step = dy > 0 ? 4.0 : -4.0
                _ = HardwareControl.shared.adjustPrimaryBrightness(delta: step)
                if self.panel.isShown {
                    self.model.displays = HardwareControl.shared.listDisplays()
                }
                return nil
            }
            return event
        }

        HardwareControl.shared.onCaffeinateChanged = { [weak self] active in
            DispatchQueue.main.async {
                self?.model.isCaffeinateOn = active
                self?.model.caffeinateLabel = HardwareControl.shared.caffeinateRemainingLabel
            }
        }
        updateIcon()
    }

    private func updateIcon() {
        let img = NSImage(systemSymbolName: "wrench.and.screwdriver", accessibilityDescription: "MacKit 控制中心")
        img?.isTemplate = true
        statusItem.button?.image = img
    }

    @objc private func handleClick() {
        let now = ProcessInfo.processInfo.systemUptime
        if panel.isShown {
            closePopover()
            return
        }
        if now - panel.lastGlobalCloseTime < 0.08 { return }
        openPopover()
    }

    private func fittedSize() -> NSSize {
        hosting.view.layoutSubtreeIfNeeded()
        let fitted = hosting.sizeThatFits(in: NSSize(width: 332, height: 900))
        return NSSize(width: 332, height: max(260, ceil(fitted.height)))
    }

    private func updatePopoverSize() {
        panel.updateSize(fittedSize())
    }

    private func openPopover() {
        guard let btn = statusItem.button else { return }
        onWillOpen?()
        panel.show(relativeTo: btn, size: fittedSize())

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.model.refresh()
            if MouseFixEngine.shared.config.enabled && MouseFixEngine.shared.hasAccessibilityPermission {
                MouseFixEngine.shared.start()
            }
            self.updatePopoverSize()
        }
    }

    func closePopover() {
        panel.closePanel()
    }
}
