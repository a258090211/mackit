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

final class ControlCenterMenuController: NSObject, NSPopoverDelegate {
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private let hosting: NSHostingController<ControlCenterView>
    private let model = ControlCenterModel()
    private var globalMonitor: Any?
    private var lastGlobalCloseTime: TimeInterval = 0
    var onWillOpen: (() -> Void)?

    override init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = "com.local.mackit.controlcenter"

        popover = NSPopover()
        popover.behavior = .applicationDefined
        popover.animates = false

        // Temporary placeholder; replaced right after super.init()
        hosting = NSHostingController(rootView: ControlCenterView(model: model, onClosePopover: {}))

        super.init()
        popover.delegate = self

        model.refresh()
        hosting.rootView = ControlCenterView(
            model: model,
            onClosePopover: { [weak self] in self?.closePopover() },
            onSizeMayChange: { [weak self] in self?.updatePopoverSize() }
        )
        popover.contentViewController = hosting
        updatePopoverSize()

        if let btn = statusItem.button {
            btn.target = self
            btn.action = #selector(handleClick)
            btn.sendAction(on: [.leftMouseDown])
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
        if popover.isShown {
            closePopover()
            return
        }
        // On macOS 27, MenuBarAgent delivers the click to globalMonitor a few ms before handleClick;
        // avoid immediately reopening a popover that was just closed by clicking our own icon.
        if now - lastGlobalCloseTime < 0.08 { return }
        openPopover()
    }

    private func updatePopoverSize() {
        hosting.view.layoutSubtreeIfNeeded()
        let fitted = hosting.sizeThatFits(in: NSSize(width: 332, height: 900))
        let size = NSSize(width: 332, height: max(260, ceil(fitted.height)))
        hosting.view.frame.size = size
        popover.contentSize = size
    }

    private func openPopover() {
        guard let btn = statusItem.button else { return }
        onWillOpen?()
        updatePopoverSize()
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: btn.bounds, of: btn, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.model.refresh()
            if MouseFixEngine.shared.config.enabled && MouseFixEngine.shared.hasAccessibilityPermission {
                MouseFixEngine.shared.start()
            }
            self.updatePopoverSize()
        }

        stopMonitor()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self = self, self.popover.isShown else { return }
            self.globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                self?.lastGlobalCloseTime = ProcessInfo.processInfo.systemUptime
                self?.closePopover()
            }
        }
    }

    func closePopover() {
        stopMonitor()
        if popover.isShown { popover.performClose(nil) }
    }

    private func stopMonitor() {
        if let m = globalMonitor {
            NSEvent.removeMonitor(m)
            globalMonitor = nil
        }
    }

    func popoverShouldDetach(_ popover: NSPopover) -> Bool { false }
}
