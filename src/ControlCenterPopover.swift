import Cocoa
import SwiftUI

enum ControlCenterTab: Int, CaseIterable, Identifiable {
    case controlCenter = 0
    case mouse = 1
    case mole = 2

    var id: Int { rawValue }
    var label: String {
        switch self {
        case .controlCenter: return "控制"
        case .mouse: return "鼠标"
        case .mole: return "Mole"
        }
    }

    var icon: String {
        switch self {
        case .controlCenter: return "slider.horizontal.3"
        case .mouse: return "computermouse"
        case .mole: return "wand.and.stars"
        }
    }
}

final class ControlCenterModel: ObservableObject {
    @Published var isCaffeinateOn: Bool = false
    @Published var caffeinateLabel: String = ""
    @Published var preventDisplaySleep: Bool = true
    @Published var desktopIconsVisible: Bool = true
    @Published var hiddenFilesVisible: Bool = false
    @Published var isDarkMode: Bool = false
    @Published var nightShiftAvailable: Bool = false
    @Published var nightShiftEnabled: Bool = false
    @Published var trueToneAvailable: Bool = false
    @Published var trueToneEnabled: Bool = false
    @Published var displays: [DisplayEntry] = []
    @Published var hiDPIStatusMessage: String = ""
    @Published var kbdAvailable: Bool = false
    @Published var kbdBrightness: Double = 0
    @Published var selectedTab: ControlCenterTab = .controlCenter

    func refresh() {
        let hw = HardwareControl.shared
        let visual = SystemVisualController.shared

        isCaffeinateOn = hw.isCaffeinateOn
        caffeinateLabel = hw.caffeinateRemainingLabel
        preventDisplaySleep = hw.preventDisplaySleep
        desktopIconsVisible = hw.isDesktopIconsVisible()
        hiddenFilesVisible = hw.isHiddenFilesVisible()

        isDarkMode = visual.isDarkMode
        nightShiftAvailable = visual.isNightShiftAvailable
        nightShiftEnabled = visual.isNightShiftEnabled
        trueToneAvailable = visual.isTrueToneAvailable
        trueToneEnabled = visual.isTrueToneEnabled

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
    @ObservedObject var glassSettings = GlassMaterialSettings.shared
    @State private var showGlassDrawer = false
    @State private var showDisplayAdvancedDrawer = false
    var onClosePopover: () -> Void
    var onSizeMayChange: () -> Void = {}
    var onMeasuredHeight: (CGFloat) -> Void = { _ in }

    static let panelWidth: CGFloat = 344
    static let maxPanelHeight: CGFloat = 580
    static let topChromeHeight: CGFloat = 52
    static let bottomChromeHeight: CGFloat = 36
    static var chromeHeight: CGFloat { topChromeHeight + bottomChromeHeight }

    @State private var contentHeight: CGFloat = 370

    private var primaryTabItems: [PanelPrimaryTabItem<ControlCenterTab>] {
        ControlCenterTab.allCases.map {
            PanelPrimaryTabItem(value: $0, title: $0.label, icon: $0.icon)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Pinned Level-1 Primary Tab Bar (exact 52pt, always locked to top edge)
            VStack(spacing: 0) {
                PanelPrimaryTabBar(items: primaryTabItems, selection: $model.selectedTab)
                    .padding(.horizontal, PanelMetrics.panelPadding)
                    .padding(.top, 10)
                    .padding(.bottom, 8)
                PanelSectionDivider()
                    .padding(.horizontal, PanelMetrics.panelPadding)
            }
            .frame(height: Self.topChromeHeight, alignment: .bottom)

            // Flexible ScrollView fills the live window bounds between top & bottom chrome
            // so during window height animation the top bar NEVER shifts or bounces.
            ScrollView(.vertical, showsIndicators: false) {
                Group {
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
                .padding(.horizontal, PanelMetrics.panelPadding)
                .padding(.vertical, 10)
                .onPanelHeightChange { h in
                    let clampedContent = max(160, ceil(h))
                    if abs(clampedContent - contentHeight) > 0.5 {
                        contentHeight = clampedContent
                    }
                    let targetTotal = min(Self.maxPanelHeight, clampedContent + Self.chromeHeight)
                    onMeasuredHeight(targetTotal)
                }
            }
            .frame(maxHeight: .infinity)

            // Pinned Minimal Footer Bar (exact 36pt, always locked to bottom edge)
            VStack(spacing: 0) {
                PanelSectionDivider()
                    .padding(.horizontal, PanelMetrics.panelPadding)
                footerBar
                    .padding(.horizontal, PanelMetrics.panelPadding + 2)
                    .frame(maxHeight: .infinity)
            }
            .frame(height: Self.bottomChromeHeight)
        }
        .frame(width: Self.panelWidth)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var mainControlCenterBody: some View {
        VStack(spacing: PanelMetrics.sectionSpacing) {
            // 1. 4-Column Square Quick Action Grid (Status Trio calm monochrome + single cyan active tint)
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    PanelQuickActionTile(
                        icon: model.isCaffeinateOn ? "cup.and.saucer.fill" : "cup.and.saucer",
                        title: "防休眠",
                        subtitle: model.isCaffeinateOn ? model.caffeinateLabel : "已关闭",
                        isActive: model.isCaffeinateOn
                    ) {
                        HardwareControl.shared.toggleCaffeinate()
                        model.refresh()
                    }

                    PanelQuickActionTile(
                        icon: model.preventDisplaySleep ? "display" : "moon.zzz",
                        title: "防锁屏",
                        subtitle: model.preventDisplaySleep ? "已开启" : "仅防休眠",
                        isActive: model.preventDisplaySleep
                    ) {
                        HardwareControl.shared.preventDisplaySleep.toggle()
                        model.refresh()
                    }

                    PanelQuickActionTile(
                        icon: model.desktopIconsVisible ? "macwindow" : "eye.slash",
                        title: "桌面图标",
                        subtitle: model.desktopIconsVisible ? "显示中" : "已隐藏",
                        isActive: !model.desktopIconsVisible
                    ) {
                        _ = HardwareControl.shared.toggleDesktopIcons()
                        model.refresh()
                    }

                    PanelQuickActionTile(
                        icon: model.isDarkMode ? "moon.fill" : "sun.max",
                        title: "深色模式",
                        subtitle: model.isDarkMode ? "已开启" : "已关闭",
                        isActive: model.isDarkMode,
                        useNeutralActive: true
                    ) {
                        SystemVisualController.shared.toggleDarkMode()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { model.refresh() }
                    }
                }

                HStack(spacing: 6) {
                    PanelQuickActionTile(
                        icon: model.hiddenFilesVisible ? "doc.text.magnifyingglass" : "doc",
                        title: "隐藏文件",
                        subtitle: model.hiddenFilesVisible ? "已显示" : "已隐藏",
                        isActive: model.hiddenFilesVisible
                    ) {
                        _ = HardwareControl.shared.toggleHiddenFiles()
                        model.refresh()
                    }

                    if model.nightShiftAvailable {
                        PanelQuickActionTile(
                            icon: model.nightShiftEnabled ? "sunset.fill" : "sunset",
                            title: "夜览",
                            subtitle: model.nightShiftEnabled ? "已开启" : "已关闭",
                            isActive: model.nightShiftEnabled
                        ) {
                            SystemVisualController.shared.toggleNightShift()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { model.refresh() }
                        }
                    }

                    if model.trueToneAvailable {
                        PanelQuickActionTile(
                            icon: model.trueToneEnabled ? "sun.and.horizon.fill" : "sun.and.horizon",
                            title: "原彩",
                            subtitle: model.trueToneEnabled ? "已开启" : "已关闭",
                            isActive: model.trueToneEnabled
                        ) {
                            SystemVisualController.shared.toggleTrueTone()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { model.refresh() }
                        }
                    }

                    PanelQuickActionTile(
                        icon: "sparkles",
                        title: "清洁屏幕",
                        subtitle: "点按执行",
                        isActive: false
                    ) {
                        onClosePopover()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                            HardwareControl.shared.startCleanMode()
                        }
                    }
                }

                // Subtle inline caffeinate timer row (no heavy card box)
                HStack(spacing: 5) {
                    Text("防休眠定时")
                        .font(.system(size: 10.5))
                        .foregroundColor(.secondary)
                    Spacer()
                    ForEach([("常驻", 0), ("30m", 1800), ("1h", 3600), ("2h", 7200)], id: \.0) { item in
                        PanelPillButton(
                            title: item.0,
                            isActive: model.isCaffeinateOn && model.caffeinateLabel == item.0,
                            tint: Color.accentColor,
                            fontSize: 10,
                            horizontalPadding: 7,
                            verticalPadding: 2.5
                        ) {
                            HardwareControl.shared.startCaffeinate(seconds: item.1)
                            model.refresh()
                        }
                    }
                }
                .padding(.top, 2)
                .padding(.horizontal, 2)
            }

            PanelSectionDivider()

            // 2. Display Brightness, DDC Volume, EDR & Keyboard Backlight (unified slim bars)
            VStack(alignment: .leading, spacing: 9) {
                let externalDisplays = model.displays.filter { !$0.isBuiltin }

                ForEach($model.displays) { $entry in
                    VStack(spacing: 4) {
                        // Header line: icon + display name + trailing % + action buttons
                        HStack(spacing: 5) {
                            Image(systemName: entry.isBuiltin ? "laptopcomputer" : "display")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(.secondary)
                                .frame(width: 14)

                            Text(entry.name)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(.primary)
                                .lineLimit(1)

                            Spacer(minLength: 4)

                            if entry.supportsEDR {
                                Button {
                                    let next = ExtraBrightnessManager.shared.toggleExtraBrightness(for: entry.id)
                                    entry.edrBoost = next
                                } label: {
                                    Image(systemName: entry.edrBoost > 1.02 ? "sun.max.trianglebadge.exclamationmark.fill" : "sun.max.trianglebadge.exclamationmark")
                                        .font(.system(size: 11))
                                        .foregroundColor(entry.edrBoost > 1.02 ? Color.accentColor : .secondary)
                                        .frame(width: 18, height: 18)
                                }
                                .buttonStyle(.panelHover(cornerRadius: 5, washInset: 1))
                                .help("XDR/HDR 超亮模式（突破 100% SDR 亮度上限）")
                            }

                            if !entry.isBuiltin && entry.usesDDC {
                                Menu {
                                    ForEach(NativeDDC.InputSource.allCases) { src in
                                        Button {
                                            HardwareControl.shared.setDisplayInputSource(entry, source: src)
                                            entry.inputSource = src.rawValue
                                        } label: {
                                            if let cur = entry.inputSource, (cur & 0xFF) == src.rawValue {
                                                Label(src.label, systemImage: "checkmark")
                                            } else {
                                                Text(src.label)
                                            }
                                        }
                                    }
                                } label: {
                                    Image(systemName: "rectangle.connected.to.line.below")
                                        .font(.system(size: 10.5))
                                        .foregroundColor(.secondary)
                                        .frame(width: 18, height: 18)
                                }
                                .menuStyle(.borderlessButton)
                                .panelHoverHighlight(cornerRadius: 5, washInset: 1)
                                .fixedSize()
                                .help("切换外接显示器信号输入源")
                            }

                            if !entry.isBuiltin && entry.id == externalDisplays.first?.id {
                                Button {
                                    showDisplayAdvancedDrawer.toggle()
                                    DispatchQueue.main.async { onSizeMayChange() }
                                } label: {
                                    Image(systemName: "gearshape")
                                        .font(.system(size: 11))
                                        .foregroundColor(showDisplayAdvancedDrawer ? Color.accentColor : .secondary)
                                        .frame(width: 18, height: 18)
                                }
                                .buttonStyle(.panelHover(cornerRadius: 5, washInset: 1))
                                .help("分辨率与 HiDPI 设置")
                            }

                            Text("\(Int(entry.brightness.rounded()))%")
                                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .frame(minWidth: 34, alignment: .trailing)
                        }

                        // Slim brightness bar (matches Glass Transparency slider style)
                        HStack(spacing: 7) {
                            Image(systemName: "sun.max")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(.secondary)
                                .frame(width: 14)

                            PanelCapsuleSlider(
                                value: Binding(
                                    get: { entry.brightness },
                                    set: { newVal in
                                        entry.brightness = newVal
                                        HardwareControl.shared.setDisplayBrightness(entry, percent: newVal)
                                    }
                                ),
                                range: HardwareControl.shared.brightnessRange(for: entry),
                                variant: .slim
                            )
                        }

                        // EDR fine-tuning slim bar when Extra Brightness is active
                        if entry.supportsEDR && entry.edrBoost > 1.02 {
                            HStack(spacing: 7) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(Color.accentColor)
                                    .frame(width: 14)

                                PanelCapsuleSlider(
                                    value: Binding(
                                        get: { entry.edrBoost },
                                        set: { newVal in
                                            entry.edrBoost = newVal
                                            ExtraBrightnessManager.shared.setBoost(for: entry.id, boost: newVal)
                                        }
                                    ),
                                    range: 1.0...max(1.2, entry.maxEDRHeadroom),
                                    variant: .slim,
                                    tint: Color.accentColor
                                )

                                Text("\(Int((entry.edrBoost * 100).rounded()))%")
                                    .font(.system(size: 10, weight: .medium, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(Color.accentColor)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .frame(minWidth: 34, alignment: .trailing)
                            }
                        }

                        // DDC Volume slim bar
                        if !entry.isBuiltin && entry.usesDDC, let vol = entry.volume {
                            HStack(spacing: 7) {
                                Button {
                                    let muted = HardwareControl.shared.toggleDisplayMute(entry)
                                    entry.isMuted = muted
                                } label: {
                                    Image(systemName: entry.isMuted || vol <= 0 ? "speaker.slash" : "speaker.wave.2")
                                        .font(.system(size: 11))
                                        .foregroundColor(entry.isMuted ? PanelPalette.softRed : .secondary)
                                        .frame(width: 14, height: 16)
                                }
                                .buttonStyle(.panelHover(cornerRadius: 5, washInset: 1))
                                .help("切换外接屏静音")

                                PanelCapsuleSlider(
                                    value: Binding(
                                        get: { entry.volume ?? 0 },
                                        set: { newVal in
                                            entry.volume = newVal
                                            if newVal > 0 { entry.isMuted = false }
                                            HardwareControl.shared.setDisplayVolume(entry, percent: newVal)
                                        }
                                    ),
                                    range: 0...100,
                                    variant: .slim
                                )

                                Text(entry.isMuted ? "静音" : "\(Int(vol.rounded()))%")
                                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .frame(minWidth: 34, alignment: .trailing)
                            }
                        }
                    }
                }

                // Inline External Display Resolution & HiDPI Drawer
                if showDisplayAdvancedDrawer && !externalDisplays.isEmpty {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("外接屏分辨率与 HiDPI 平滑缩放")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(.secondary)

                        ForEach(externalDisplays) { ext in
                            let modes = HiDPIManager.shared.availableResolutions(for: ext.id)
                            let hasOverride = HiDPIManager.shared.hasMacKitOverride(for: ext.id)
                            HStack(spacing: 5) {
                                Text(ext.name)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .lineLimit(1)
                                Spacer(minLength: 4)

                                if !modes.isEmpty {
                                    Menu {
                                        ForEach(modes) { opt in
                                            Button {
                                                _ = HiDPIManager.shared.applyResolution(opt, for: ext.id)
                                                model.refresh()
                                            } label: {
                                                if opt.isCurrent {
                                                    Label(opt.label, systemImage: "checkmark")
                                                } else {
                                                    Text(opt.label)
                                                }
                                            }
                                        }
                                    } label: {
                                        Text(modes.first(where: { $0.isCurrent })?.label ?? "分辨率")
                                            .font(.system(size: 9.5, weight: .medium))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 2)
                                            .background(
                                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                                    .fill(Color.primary.opacity(0.07))
                                            )
                                    }
                                    .menuStyle(.borderlessButton)
                                    .fixedSize()
                                }

                                PanelPillButton(
                                    title: hasOverride ? "还原HiDPI" : "注入HiDPI",
                                    isActive: true,
                                    tint: hasOverride ? PanelPalette.warmAmber : Color.accentColor,
                                    fontSize: 9.5,
                                    horizontalPadding: 6,
                                    verticalPadding: 2
                                ) {
                                    if hasOverride {
                                        HiDPIManager.shared.removeHiDPIOverride(for: ext.id) { _, msg in
                                            model.hiDPIStatusMessage = msg
                                            model.refresh()
                                            DispatchQueue.main.async { onSizeMayChange() }
                                        }
                                    } else {
                                        HiDPIManager.shared.installSmoothHiDPIOverride(for: ext.id, displayName: ext.name) { _, msg in
                                            model.hiDPIStatusMessage = msg
                                            model.refresh()
                                            DispatchQueue.main.async { onSizeMayChange() }
                                        }
                                    }
                                }
                            }
                        }

                        if !model.hiDPIStatusMessage.isEmpty {
                            Text(model.hiDPIStatusMessage)
                                .font(.system(size: 10))
                                .foregroundColor(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(9)
                    .panelCardSurface(cornerRadius: 9)
                }

                // Keyboard Backlight Row (matches slim brightness bar style)
                if model.kbdAvailable {
                    VStack(spacing: 4) {
                        HStack(spacing: 5) {
                            Button {
                                model.kbdBrightness = HardwareControl.shared.kbdToggle()
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: model.kbdBrightness > 0 ? "light.max" : "light.min")
                                        .font(.system(size: 11))
                                        .foregroundColor(.secondary)
                                        .frame(width: 14)
                                    Text("键盘背光")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundColor(.primary)
                                }
                            }
                            .buttonStyle(.panelHover(cornerRadius: 5, washInset: 2))
                            .help("开关键盘背光")

                            Spacer()

                            Button {
                                HardwareControl.shared.kbdSetAuto(true)
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                    model.refresh()
                                }
                            } label: {
                                Text("自动")
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundColor(.secondary)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1.5)
                            }
                            .buttonStyle(.panelHover(cornerRadius: 4, washInset: 1))

                            Text("\(Int(model.kbdBrightness.rounded()))%")
                                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .frame(minWidth: 34, alignment: .trailing)
                        }

                        HStack(spacing: 7) {
                            Image(systemName: "keyboard")
                                .font(.system(size: 10.5))
                                .foregroundColor(.secondary)
                                .frame(width: 14)

                            PanelCapsuleSlider(
                                value: Binding(
                                    get: { model.kbdBrightness },
                                    set: { newVal in
                                        model.kbdBrightness = newVal
                                        HardwareControl.shared.kbdSet(newVal)
                                    }
                                ),
                                range: 0...100,
                                variant: .slim
                            )
                        }
                    }
                }
            }

            PanelSectionDivider()

            // 3. Glass Appearance Drawer
            VStack(spacing: 6) {
                Button {
                    showGlassDrawer.toggle()
                    DispatchQueue.main.async { onSizeMayChange() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles.rectangle.stack")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .frame(width: 16)
                        Text("玻璃外观")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(.primary)
                        Spacer()
                        Text("\(glassSettings.appearanceMode.title) · \(glassSettings.levelName)")
                            .font(.system(size: 10))
                            .foregroundColor(.secondary)
                        Image(systemName: showGlassDrawer ? "chevron.up" : "chevron.down")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.panelHover(cornerRadius: 7, washInset: 4))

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

                        HStack(spacing: 7) {
                            Text("通透度")
                                .font(.system(size: 10.5))
                                .foregroundColor(.secondary)
                            PanelCapsuleSlider(
                                value: Binding(
                                    get: { Double(glassSettings.level) },
                                    set: { glassSettings.level = Int($0.rounded()) }
                                ),
                                range: 0...5,
                                step: 1,
                                variant: .slim
                            )
                            Text(glassSettings.levelName)
                                .font(.system(size: 10))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .frame(minWidth: 44, alignment: .trailing)
                        }
                    }
                    .padding(9)
                    .panelCardSurface(cornerRadius: 9)
                }
            }
        }
    }

    // Pinned Minimal Monochrome Footer
    private var footerBar: some View {
        HStack(spacing: 8) {
            switch updater.state {
            case .checking:
                HStack(spacing: 4) {
                    ProgressView().controlSize(.mini)
                    Text("检查更新…")
                        .font(.system(size: 10.5))
                        .foregroundColor(.secondary)
                }
            case .upToDate:
                Text("v\(updater.currentVersion)")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
            case let .available(version, _, _):
                PanelPillButton(
                    title: "更新 v\(version)",
                    isActive: true,
                    tint: Color.accentColor,
                    fontSize: 10,
                    horizontalPadding: 6,
                    verticalPadding: 2
                ) {
                    updater.installAvailableUpdate()
                }
            case .downloading:
                HStack(spacing: 4) {
                    ProgressView().controlSize(.mini)
                    Text("下载中…")
                        .font(.system(size: 10.5))
                        .foregroundColor(.secondary)
                }
            case .installing:
                Text("安装中…")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
            case let .failed(msg):
                Button(msg) {
                    updater.checkForUpdates(manual: true)
                }
                .buttonStyle(.panelHover(cornerRadius: 5, washInset: 2))
                .font(.system(size: 10))
                .foregroundColor(PanelPalette.warmAmber)
                .lineLimit(1)
            case .idle:
                Button("v\(updater.currentVersion) · 检查更新") {
                    updater.checkForUpdates(manual: true)
                }
                .buttonStyle(.panelHover(cornerRadius: 5, washInset: 3))
                .font(.system(size: 10.5))
                .foregroundColor(.secondary)
            }

            Spacer()

            Button("退出") {
                HardwareControl.shared.stopCaffeinate(clearPersistence: false)
                MouseFixEngine.shared.stop()
                LogitechButtonDiverter.shared.restoreNativeBehavior()
                NSApp.terminate(nil)
            }
            .buttonStyle(.panelHover(cornerRadius: 6, washInset: 3))
            .font(.system(size: 10.5, weight: .medium))
            .foregroundColor(.secondary)
        }
    }
}

final class ControlCenterMenuController: NSObject {
    private let statusItem: NSStatusItem
    private let panel: GlassPopoverPanel
    private let hosting: NSHostingController<ControlCenterView>
    private let model = ControlCenterModel()
    private var scrollMonitor: Any?
    private var measuredHeight: CGFloat = 458
    var onWillOpen: (() -> Void)?

    override init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = "com.local.mackit.controlcenter"

        // Temporary placeholder; replaced right after super.init()
        hosting = NSHostingController(rootView: ControlCenterView(model: model, onClosePopover: {}))
        hosting.sizingOptions = []
        panel = GlassPopoverPanel(contentViewController: hosting)

        super.init()

        model.refresh()
        hosting.rootView = ControlCenterView(
            model: model,
            onClosePopover: { [weak self] in self?.closePopover() },
            onSizeMayChange: {},
            onMeasuredHeight: { [weak self] height in
                guard let self else { return }
                let clamped = min(ControlCenterView.maxPanelHeight, max(260, ceil(height)))
                if abs(clamped - self.measuredHeight) > 0.5 {
                    self.measuredHeight = clamped
                    self.panel.updateSize(
                        NSSize(width: ControlCenterView.panelWidth, height: clamped),
                        animated: self.panel.isShown
                    )
                }
            }
        )
        panel.updateSize(NSSize(width: ControlCenterView.panelWidth, height: measuredHeight))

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
                self?.updateIcon()
            }
        }
        updateIcon()
    }

    private func updateIcon() {
        let img = Self.drawControlCenterIcon(caffeinateActive: model.isCaffeinateOn)
        img.accessibilityDescription = "MacKit 控制中心"
        statusItem.button?.image = img
    }

    /// Custom Retina-crisp 18×18 template emblem:
    /// Top row: 2 mini control tiles (left solid, right outlined — fills when Caffeinate is active).
    /// Bottom row: sleek horizontal slider capsule with centered knob.
    private static func drawControlCenterIcon(caffeinateActive: Bool) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            NSColor.black.setFill()
            NSColor.black.setStroke()

            // Top-left tile (solid rounded square)
            let tlRect = CGRect(x: 1.5, y: 2.0, width: 6.4, height: 6.2)
            let tlPath = NSBezierPath(roundedRect: tlRect, xRadius: 1.9, yRadius: 1.9)
            tlPath.fill()

            // Top-right tile (outlined by default; solid when Caffeinate is active)
            let trRect = CGRect(x: 10.1, y: 2.0, width: 6.4, height: 6.2)
            if caffeinateActive {
                let trPath = NSBezierPath(roundedRect: trRect, xRadius: 1.9, yRadius: 1.9)
                trPath.fill()
            } else {
                let trPath = NSBezierPath(roundedRect: trRect.insetBy(dx: 0.65, dy: 0.65), xRadius: 1.4, yRadius: 1.4)
                trPath.lineWidth = 1.3
                trPath.stroke()
            }

            // Bottom row: sleek horizontal slider capsule
            let trackRect = CGRect(x: 1.5, y: 10.6, width: 15.0, height: 5.2)
            let trackRadius: CGFloat = 2.6

            // Outer capsule outline
            let outlinePath = NSBezierPath(roundedRect: trackRect.insetBy(dx: 0.65, dy: 0.65), xRadius: trackRadius - 0.5, yRadius: trackRadius - 0.5)
            outlinePath.lineWidth = 1.3
            outlinePath.stroke()

            // Left active fill portion inside the capsule
            ctx.saveGState()
            let clipPath = CGPath(roundedRect: trackRect, cornerWidth: trackRadius, cornerHeight: trackRadius, transform: nil)
            ctx.addPath(clipPath)
            ctx.clip()

            let fillRect = CGRect(x: trackRect.minX, y: trackRect.minY, width: 9.6, height: trackRect.height)
            NSBezierPath(rect: fillRect).fill()

            // Crisp punched-out circular knob near the end of the active fill
            ctx.setBlendMode(.clear)
            let knobDiameter: CGFloat = 2.6
            let knobRect = CGRect(
                x: trackRect.minX + 7.2,
                y: trackRect.midY - knobDiameter / 2,
                width: knobDiameter,
                height: knobDiameter
            )
            ctx.fillEllipse(in: knobRect)
            ctx.restoreGState()

            return true
        }
        img.isTemplate = true
        return img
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

    private func openPopover() {
        guard let btn = statusItem.button else { return }
        onWillOpen?()
        panel.show(relativeTo: btn, size: NSSize(width: ControlCenterView.panelWidth, height: measuredHeight))

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.model.refresh()
            if MouseFixEngine.shared.config.enabled && MouseFixEngine.shared.hasAccessibilityPermission {
                MouseFixEngine.shared.start()
            }
        }
    }

    func closePopover() {
        panel.closePanel()
    }
}
