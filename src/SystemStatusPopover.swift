import Cocoa
import SwiftUI

// MARK: - Smooth Area Sparkline (Status Trio-inspired)

private struct MiniAreaChart: View {
    let values: [Double]
    let tint: Color

    @ObservedObject private var glassSettings = GlassMaterialSettings.shared

    var body: some View {
        GeometryReader { geo in
            let count = SystemMetricsCollector.historyCapacity
            let padded = Array(repeating: 0.0, count: max(0, count - values.count)) + values
            let w = max(1, geo.size.width)
            let h = max(1, geo.size.height)
            let stepX = padded.count > 1 ? w / CGFloat(padded.count - 1) : w
            let isSolid = PanelCardSurfaceMode.current(level: glassSettings.level) == .solid

            let points: [CGPoint] = padded.enumerated().map { idx, raw in
                let clamped = max(0.04, min(1.0, raw))
                let x = CGFloat(idx) * stepX
                let y = h - CGFloat(clamped) * (h - 2) - 1
                return CGPoint(x: x, y: y)
            }

            ZStack {
                // Under-curve gradient fill
                Path { path in
                    guard let first = points.first, let last = points.last else { return }
                    path.move(to: CGPoint(x: first.x, y: h))
                    path.addLine(to: first)
                    for pt in points.dropFirst() {
                        path.addLine(to: pt)
                    }
                    path.addLine(to: CGPoint(x: last.x, y: h))
                    path.closeSubpath()
                }
                .fill(
                    LinearGradient(
                        colors: [
                            tint.opacity(isSolid ? 0.34 : 0.45),
                            tint.opacity(isSolid ? 0.04 : 0.06)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                // Crisp metric stroke
                Path { path in
                    guard let first = points.first else { return }
                    path.move(to: first)
                    for pt in points.dropFirst() {
                        path.addLine(to: pt)
                    }
                }
                .stroke(tint.opacity(0.92), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
        }
        .frame(height: 22)
    }
}

// MARK: - Popover SwiftUI View

struct SystemStatusPopoverView: View {
    @ObservedObject var store = SystemMonitorStore.shared
    @ObservedObject var fan = FanController.shared
    var onSizeMayChange: () -> Void = {}
    var onMeasuredHeight: (CGFloat) -> Void = { _ in }

    @State private var sliderRPM: Double = 3500
    @State private var isDraggingRPM: Bool = false
    @State private var showDisplaySettings: Bool = false
    @State private var showTrends: Bool = false

    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        let snap = store.snapshot

        VStack(spacing: PanelMetrics.sectionSpacing) {
            // 1. Top Open-Bottom Horseshoe Ring Strip (Status Trio HardwareRingStrip)
            hardwareRingStrip(snap: snap)

            // 2. Monochrome Compact Summary Info Bar (Status Trio CompactSummaryInfoBar)
            compactSummaryInfoBar(snap: snap)

            // Optional Live Area Trend Cards (CPU / RAM)
            if showTrends {
                HStack(spacing: 6) {
                    trendCard(
                        title: "CPU 趋势",
                        value: "\(snap.cpuPercent)%",
                        tint: loadColor(percent: snap.cpuPercent, warn: 75, high: 90, normal: PanelPalette.sageGreen),
                        history: snap.cpuHistory
                    )

                    let memTint: Color = store.memoryPressure == .critical
                        ? PanelPalette.softRed
                        : PanelPalette.warmAmber
                    trendCard(
                        title: "内存趋势",
                        value: String(format: "%.1fG", snap.memoryUsedGB),
                        tint: memTint,
                        history: snap.memoryHistory
                    )
                }
            }

            // 3. Battery & 3-Card Power Flow Section (exact Status Trio layout)
            if let batPct = snap.batteryPercent {
                PanelSectionDivider()
                batteryPowerSection(snap: snap, batPct: batPct)
            }

            // 4. Fan Control Section (borderless section separated by hairline)
            if let rpm = snap.fanRPM {
                PanelSectionDivider()
                fanControlSection(snap: snap, rpm: rpm)
            }

            // Optional Menu Bar Display Settings Drawer
            if showDisplaySettings {
                PanelSectionDivider()
                displaySettingsDrawer
            }

            // Minimal Monochrome Footer Bar
            PanelSectionDivider()
            HStack(spacing: 8) {
                Button {
                    showDisplaySettings.toggle()
                    DispatchQueue.main.async { onSizeMayChange() }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "menubar.rectangle")
                            .font(.system(size: 11))
                        Text("状态栏设置")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundColor(showDisplaySettings ? .primary : .secondary)
                }
                .buttonStyle(.panelHover(cornerRadius: 6, washInset: 4))

                Spacer()

                Button {
                    showTrends.toggle()
                    DispatchQueue.main.async { onSizeMayChange() }
                } label: {
                    HStack(spacing: 3.5) {
                        Image(systemName: "chart.xyaxis.line")
                            .font(.system(size: 10.5))
                        Text("趋势图")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundColor(showTrends ? .primary : .secondary)
                }
                .buttonStyle(.panelHover(cornerRadius: 6, washInset: 4))
            }
            .padding(.horizontal, 2)
        }
        .padding(PanelMetrics.panelPadding)
        .frame(width: 324)
        .fixedSize(horizontal: false, vertical: true)
        .onPanelHeightChange { height in
            onMeasuredHeight(height)
        }
        .onAppear {
            fan.refreshAuthStatus()
            let initialTarget = snap.fanTargetRPM > 0 ? Double(snap.fanTargetRPM) : Double(snap.fanRPM ?? 3000)
            sliderRPM = min(snap.fanMaxRPM, max(snap.fanMinRPM, initialTarget))
        }
        .onChange(of: snap.fanTargetRPM) { newTarget in
            if !isDraggingRPM && newTarget > 0 {
                sliderRPM = min(snap.fanMaxRPM, max(snap.fanMinRPM, Double(newTarget)))
            }
        }
        .onChange(of: store.config) { _ in
            DispatchQueue.main.async { onSizeMayChange() }
        }
    }

    // MARK: - Subviews

    private var displaySettingsDrawer: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("菜单栏显示项与顺序（从左到右）")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(.secondary)
                Spacer()
                if store.config.metricOrder != MenuBarMetricKind.allCases {
                    Button("重置顺序") {
                        store.config.resetMetricOrder()
                    }
                    .buttonStyle(.panelHover(cornerRadius: 5, washInset: 2))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.primary)
                }
            }

            VStack(spacing: 3) {
                ForEach(Array(store.config.metricOrder.enumerated()), id: \.element.id) { idx, kind in
                    let enabled = store.config.isEnabled(kind)
                    HStack(spacing: 6) {
                        Button {
                            store.config.setEnabled(!enabled, for: kind)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: enabled ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 11))
                                    .foregroundColor(enabled ? .primary : .secondary.opacity(0.6))
                                Text(kind.label)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(enabled ? .primary : .secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.panelHover(cornerRadius: 5, washInset: 2))

                        HStack(spacing: 2) {
                            Button {
                                store.config.moveMetric(kind, by: -1)
                            } label: {
                                Image(systemName: "chevron.up")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .frame(width: 20, height: 18)
                                    .foregroundColor(idx == 0 ? .secondary.opacity(0.3) : .secondary)
                            }
                            .buttonStyle(.panelHover(cornerRadius: 4, washInset: 0))
                            .disabled(idx == 0)

                            Button {
                                store.config.moveMetric(kind, by: 1)
                            } label: {
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .frame(width: 20, height: 18)
                                    .foregroundColor(idx == store.config.metricOrder.count - 1 ? .secondary.opacity(0.3) : .secondary)
                            }
                            .buttonStyle(.panelHover(cornerRadius: 4, washInset: 0))
                            .disabled(idx == store.config.metricOrder.count - 1)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2.5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(enabled ? Color.primary.opacity(0.06) : Color.clear)
                    )
                }
            }

            HStack(spacing: 8) {
                Picker("", selection: $store.config.stackedMenuBar) {
                    Text("双行紧凑").tag(true)
                    Text("单行").tag(false)
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
                .labelsHidden()

                Picker("", selection: $store.config.refreshInterval) {
                    Text("1s").tag(1.0)
                    Text("2s").tag(2.0)
                    Text("3s").tag(3.0)
                    Text("5s").tag(5.0)
                }
                .pickerStyle(.menu)
                .controlSize(.small)
                .frame(width: 56)
            }
        }
        .padding(9)
        .panelCardSurface(cornerRadius: PanelMetrics.cardCorner)
    }

    private func hardwareRingStrip(snap: SystemMetricsCollector.Snapshot) -> some View {
        let cpuTint = loadColor(percent: snap.cpuPercent, warn: 78, high: 92, normal: PanelPalette.sageGreen)
        let memTint: Color = store.memoryPressure == .critical
            ? PanelPalette.softRed
            : PanelPalette.warmAmber
        let diskTint = loadColor(percent: snap.diskUsedPercent, warn: 85, high: 95, normal: PanelPalette.neutralSilver)

        let cpuCenter: String = {
            if let temp = snap.temperatureCelsius {
                return "\(Int(temp.rounded()))°"
            }
            return "\(snap.cpuPercent)%"
        }()

        let ramCenter: String = {
            if let label = store.memoryPressure.label {
                return label
            }
            return "正常"
        }()

        return HStack(spacing: 6) {
            HardwareMetricRingView(
                label: "CPU",
                topText: "\(snap.cpuPercent)%",
                centerText: cpuCenter,
                progress: Double(snap.cpuPercent) / 100.0,
                tint: cpuTint
            )

            if let gpu = snap.gpuPercent {
                HardwareMetricRingView(
                    label: "GPU",
                    topText: "\(gpu)%",
                    centerText: "\(gpu)%",
                    progress: Double(gpu) / 100.0,
                    tint: loadColor(percent: gpu, warn: 78, high: 92, normal: PanelPalette.steelBlue)
                )
            }

            HardwareMetricRingView(
                label: "RAM",
                topText: "\(snap.memoryPercent)%",
                centerText: ramCenter,
                progress: Double(snap.memoryPercent) / 100.0,
                tint: memTint
            )

            HardwareMetricRingView(
                label: "SSD",
                topText: "\(snap.diskUsedPercent)%",
                centerText: "\(Int(snap.diskFreeGB.rounded()))GB",
                progress: Double(snap.diskUsedPercent) / 100.0,
                tint: diskTint
            )
        }
    }

    private func compactSummaryInfoBar(snap: SystemMetricsCollector.Snapshot) -> some View {
        HStack(spacing: 0) {
            summaryCell(
                icon: "arrow.down",
                value: MetricFormatters.formatRate(snap.netDownBytesPerSec)
            )

            summaryDivider

            summaryCell(
                icon: "arrow.up",
                value: MetricFormatters.formatRate(snap.netUpBytesPerSec)
            )

            if let rpm = snap.fanRPM {
                summaryDivider
                summaryCell(
                    icon: "fanblades",
                    value: "\(rpm) RPM"
                )
            } else if let temp = snap.temperatureCelsius {
                summaryDivider
                summaryCell(
                    icon: "thermometer.medium",
                    value: "\(Int(temp.rounded()))°C"
                )
            }

            if snap.systemLoadWatts > 0.5 {
                summaryDivider
                summaryCell(
                    icon: "bolt",
                    value: MetricFormatters.formatWatts(snap.systemLoadWatts)
                )
            }
        }
        .frame(height: 28)
        .panelCardSurface(cornerRadius: 9)
    }

    private var summaryDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.09))
            .frame(width: 1, height: 13)
    }

    private func summaryCell(icon: String, value: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(.secondary)
            Text(value)
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundColor(.primary.opacity(0.88))
                .lineLimit(1)
                .minimumScaleFactor(0.78)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 3)
    }

    private func trendCard(
        title: String,
        value: String,
        tint: Color,
        history: [Double]
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.secondary)
                Spacer()
                Text(value)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(.primary.opacity(0.9))
            }

            MiniAreaChart(values: history, tint: tint)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .panelCardSurface(cornerRadius: 10)
    }

    private func batteryPowerSection(snap: SystemMetricsCollector.Snapshot, batPct: Int) -> some View {
        let batIcon = snap.batteryExternalConnected
            ? "battery.100.bolt"
            : (batPct <= 20 ? "battery.25" : (batPct <= 60 ? "battery.50" : "battery.100"))
        let batColor: Color = snap.batteryIsCharging
            ? PanelPalette.sageGreen
            : (batPct <= 10 ? PanelPalette.softRed : (batPct <= 20 ? PanelPalette.warmAmber : PanelPalette.sageGreen))

        let statusText: String = {
            if snap.batteryIsCharging { return "正在充电" }
            if snap.batteryExternalConnected { return snap.batteryFullyCharged ? "已充满 · 已连接电源" : "已连接电源" }
            return "使用电池"
        }()

        let chargerValue = snap.batteryExternalConnected
            ? MetricFormatters.formatWatts(snap.systemPowerInWatts)
            : "0.0 W"
        let chargerSub = snap.adapterMaxWatts > 0 ? "电源 \(snap.adapterMaxWatts)W" : "充电器输入"

        let batteryWattsValue: String = {
            if snap.batteryIsCharging {
                return MetricFormatters.formatWatts(snap.batteryPowerWatts, signed: true)
            } else if snap.batteryExternalConnected {
                return "0.0 W"
            } else {
                return MetricFormatters.formatWatts(snap.batteryPowerWatts, signed: true)
            }
        }()
        let batteryWattsSub = snap.batteryIsCharging ? "正在充电" : (snap.batteryExternalConnected ? "未在充电" : "电池放电")

        let systemWattsValue = snap.systemLoadWatts > 0.1
            ? MetricFormatters.formatWatts(snap.systemLoadWatts)
            : "-- W"

        return VStack(spacing: 8) {
            // Header Row (clean, no outer box)
            HStack(spacing: 7) {
                Image(systemName: batIcon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(batColor)

                VStack(alignment: .leading, spacing: 1) {
                    Text("电池 · \(batPct)%")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text(statusText)
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }

                Spacer()

                if snap.batteryHealthPercent > 0 {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text("健康 \(snap.batteryHealthPercent)%")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.secondary)
                        if snap.batteryCycleCount > 0 {
                            Text("循环 \(snap.batteryCycleCount) 次")
                                .font(.system(size: 9.5))
                                .foregroundColor(.secondary.opacity(0.8))
                        }
                    }
                }
            }

            // 3 Compact Power Flow Cards (Status Trio style)
            HStack(spacing: 6) {
                powerFlowCard(
                    icon: "powerplug.fill",
                    value: chargerValue,
                    subtitle: chargerSub,
                    tint: .clear,
                    isActive: false
                )

                powerFlowCard(
                    icon: "battery.100",
                    value: batteryWattsValue,
                    subtitle: batteryWattsSub,
                    tint: PanelPalette.sageGreen,
                    isActive: snap.batteryIsCharging
                )

                powerFlowCard(
                    icon: "laptopcomputer",
                    value: systemWattsValue,
                    subtitle: "整机功耗",
                    tint: Color.accentColor,
                    isActive: snap.systemLoadWatts > 0.5
                )
            }

            // Power Mode Row (minimal monochrome pills)
            HStack(spacing: 5) {
                Text("电源模式")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(.secondary)
                Spacer()
                ForEach(FanController.PowerMode.allCases) { mode in
                    let isActive = (mode == .low && store.isLowPowerMode)
                    PanelPillButton(
                        title: mode.label,
                        isActive: isActive,
                        tint: isActive ? Color.accentColor : nil,
                        fontSize: 10,
                        horizontalPadding: 7,
                        verticalPadding: 2.5
                    ) {
                        fan.setPowerMode(mode) { _, _ in
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                store.sampleNow(allMetrics: true)
                            }
                        }
                    }
                    .disabled(fan.isBusy)
                }
            }
        }
    }

    private func powerFlowCard(
        icon: String,
        value: String,
        subtitle: String,
        tint: Color,
        isActive: Bool
    ) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundColor(isActive ? .primary : .secondary)
                Text(value)
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Text(subtitle)
                .font(.system(size: 9))
                .foregroundColor(isActive ? .primary.opacity(0.75) : .secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 7)
        .padding(.horizontal, 4)
        .panelCardSurface(
            tint: tint,
            isActive: isActive,
            cornerRadius: 9
        )
    }

    private func fanControlSection(snap: SystemMetricsCollector.Snapshot, rpm: Int) -> some View {
        let activePreset = FanControlPreset.matching(
            isManual: snap.fanIsManual,
            targetRPM: snap.fanTargetRPM,
            maxRPM: snap.fanMaxRPM
        )

        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: "fanblades")
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
                Text("风扇")
                    .font(.system(size: 11.5, weight: .semibold))

                Text(snap.fanIsManual ? "手动" : "自动")
                    .font(.system(size: 9.5, weight: .medium))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(Color.primary.opacity(0.08))
                    )
                    .foregroundColor(.secondary)

                Spacer()

                Text("\(rpm) RPM")
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(.primary.opacity(0.9))
            }

            // 5 Presets
            HStack(spacing: 5) {
                ForEach(FanControlPreset.allCases) { preset in
                    let isSelected = (preset == activePreset)
                    PanelPillButton(
                        title: preset.shortLabel,
                        isActive: isSelected,
                        tint: isSelected && preset != .auto ? Color.accentColor : nil,
                        fontSize: 10,
                        horizontalPadding: 4,
                        verticalPadding: 4,
                        expandWidth: true
                    ) {
                        applyPreset(preset)
                    }
                    .disabled(fan.isBusy)
                }
            }

            // Custom RPM Pure-White Slim Slider
            HStack(spacing: 8) {
                Image(systemName: "dial.low")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)

                PanelCapsuleSlider(
                    value: $sliderRPM,
                    range: snap.fanMinRPM...max(snap.fanMinRPM + 500, snap.fanMaxRPM),
                    step: 100,
                    variant: .slim,
                    isDisabled: fan.isBusy
                ) { editing in
                    isDraggingRPM = editing
                    if !editing {
                        let target = Int(sliderRPM.rounded())
                        fan.setManualRPM(target) { _, _ in
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                                store.sampleNow(allMetrics: true)
                            }
                        }
                    }
                }

                Text("\(Int(sliderRPM.rounded()))")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(.secondary)
                    .frame(width: 38, alignment: .trailing)
            }

            // Auth status / Error row (only show if busy, error, or needs auth)
            if fan.isBusy || fan.lastError != nil || !fan.isAuthorized {
                HStack(spacing: 6) {
                    if fan.isBusy {
                        ProgressView().controlSize(.mini)
                        Text("正在写入 SMC…")
                            .font(.system(size: 10))
                            .foregroundColor(.secondary)
                    } else if let err = fan.lastError {
                        Text(err)
                            .font(.system(size: 10))
                            .foregroundColor(PanelPalette.warmAmber)
                            .lineLimit(1)
                    } else {
                        Text("首次调速需一次性管理员授权")
                            .font(.system(size: 10))
                            .foregroundColor(.secondary)
                    }

                    Spacer()

                    if !fan.isAuthorized {
                        PanelPillButton(
                            title: "授权免密",
                            isActive: true,
                            tint: Color.accentColor,
                            fontSize: 10,
                            horizontalPadding: 7,
                            verticalPadding: 2.5
                        ) {
                            fan.installPasswordlessHelper { _, _ in
                                store.sampleNow(allMetrics: true)
                            }
                        }
                        .disabled(fan.isBusy)
                    }
                }
            }
        }
    }

    private func applyPreset(_ preset: FanControlPreset) {
        fan.applyPreset(preset) { _, _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                store.sampleNow(allMetrics: true)
            }
        }
    }

    private func loadColor(percent: Int, warn: Int, high: Int, normal: Color) -> Color {
        if percent >= high { return PanelPalette.softRed }
        if percent >= warn { return PanelPalette.warmAmber }
        return normal
    }
}

// MARK: - Menu Bar Controller

final class SystemStatusMenuController: NSObject {
    private let statusItem: NSStatusItem
    private let panel: GlassPopoverPanel
    private let hosting: NSHostingController<SystemStatusPopoverView>
    private var measuredHeight: CGFloat = 0
    var onWillOpen: (() -> Void)?

    override init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = "com.local.mackit.sysmonitor"

        hosting = NSHostingController(rootView: SystemStatusPopoverView())
        hosting.sizingOptions = []
        panel = GlassPopoverPanel(contentViewController: hosting)

        super.init()
        panel.onClose = {
            SystemMonitorStore.shared.isPopoverOpen = false
        }
        hosting.rootView = SystemStatusPopoverView(
            onSizeMayChange: { [weak self] in self?.updatePopoverSize() },
            onMeasuredHeight: { [weak self] height in
                guard let self else { return }
                let clamped = max(220, ceil(height))
                if abs(clamped - self.measuredHeight) > 0.5 {
                    self.measuredHeight = clamped
                    self.panel.updateSize(NSSize(width: 324, height: clamped), animated: self.panel.isShown)
                }
            }
        )
        updatePopoverSize()

        if let btn = statusItem.button {
            btn.target = self
            btn.action = #selector(handleClick)
            btn.sendAction(on: [.leftMouseDown, .rightMouseDown])
            btn.imageScaling = .scaleNone
        }

        SystemMonitorStore.shared.onMenuBarNeedsUpdate = { [weak self] in
            self?.renderMenuBar()
        }
        renderMenuBar()
    }

    // MARK: - Menu Bar Rendering

    private struct BatteryGraphic {
        let percent: Int
        let isCharging: Bool
        let externalConnected: Bool
        let fillColor: NSColor?
    }

    private struct BarCell {
        let label: String
        let value: String
        let alertColor: NSColor?
        var batteryGraphic: BatteryGraphic? = nil
    }

    private func activeCells() -> [BarCell] {
        let store = SystemMonitorStore.shared
        let cfg = store.config
        let snap = store.snapshot
        var cells: [BarCell] = []

        for kind in cfg.metricOrder where cfg.isEnabled(kind) {
            switch kind {
            case .cpu:
                let color: NSColor? = snap.cpuPercent >= 88 ? .systemRed : (snap.cpuPercent >= 72 ? .systemOrange : nil)
                cells.append(BarCell(label: "CPU", value: "\(snap.cpuPercent)%", alertColor: color))
            case .memory:
                let color: NSColor? = snap.memoryPercent >= 88 ? .systemRed : (snap.memoryPercent >= 78 ? .systemOrange : nil)
                cells.append(BarCell(label: "MEM", value: "\(snap.memoryPercent)%", alertColor: color))
            case .temperature:
                if let temp = snap.temperatureCelsius {
                    let t = Int(temp.rounded())
                    let color: NSColor? = t >= 85 ? .systemRed : (t >= 72 ? .systemOrange : nil)
                    cells.append(BarCell(label: "TMP", value: "\(t)°", alertColor: color))
                }
            case .fan:
                if let rpm = snap.fanRPM {
                    let text = snap.fanIsManual ? "M\(MetricFormatters.formatRPM(rpm))" : MetricFormatters.formatRPM(rpm)
                    cells.append(BarCell(label: "FAN", value: text, alertColor: snap.fanIsManual ? .systemOrange : nil))
                }
            case .battery:
                if let batPct = snap.batteryPercent {
                    let isLowPower = store.isLowPowerMode
                    let fillColor: NSColor?
                    if isLowPower {
                        fillColor = .systemYellow
                    } else if batPct <= 20 && !snap.batteryIsCharging && !snap.batteryExternalConnected {
                        fillColor = .systemRed
                    } else {
                        fillColor = nil
                    }
                    cells.append(BarCell(
                        label: "",
                        value: "\(batPct)%",
                        alertColor: nil,
                        batteryGraphic: BatteryGraphic(
                            percent: batPct,
                            isCharging: snap.batteryIsCharging,
                            externalConnected: snap.batteryExternalConnected,
                            fillColor: fillColor
                        )
                    ))
                }
            case .gpu:
                if let gpu = snap.gpuPercent {
                    let color: NSColor? = gpu >= 88 ? .systemRed : (gpu >= 72 ? .systemOrange : nil)
                    cells.append(BarCell(label: "GPU", value: "\(gpu)%", alertColor: color))
                }
            case .disk:
                let color: NSColor? = snap.diskUsedPercent >= 92 ? .systemRed : (snap.diskUsedPercent >= 82 ? .systemOrange : nil)
                cells.append(BarCell(label: "DSK", value: "\(snap.diskUsedPercent)%", alertColor: color))
            case .network:
                cells.append(BarCell(label: "NET", value: "↓\(MetricFormatters.formatRate(snap.netDownBytesPerSec))", alertColor: nil))
            }
        }

        if cells.isEmpty {
            cells.append(BarCell(label: "CPU", value: "\(snap.cpuPercent)%", alertColor: nil))
        }
        return cells
    }

    private func batteryPercentFont() -> NSFont {
        NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .medium)
    }

    private func batteryIconSize(for graphic: BatteryGraphic) -> NSSize {
        let pctStr = "\(graphic.percent)%" as NSString
        let pctWidth = ceil(pctStr.size(withAttributes: [.font: batteryPercentFont()]).width)
        let pctGap: CGFloat = 4.0
        let bodyWidth: CGFloat = 23.0
        let capGap: CGFloat = 1.0
        let capWidth: CGFloat = 2.0
        return NSSize(width: pctWidth + pctGap + bodyWidth + capGap + capWidth, height: 16.0)
    }

    private func drawBatteryIcon(
        in rect: NSRect,
        graphic: BatteryGraphic,
        strokeColor: NSColor,
        defaultFillColor: NSColor,
        isTemplate: Bool,
        isDarkAppearance: Bool
    ) {
        if let cg = NSGraphicsContext.current?.cgContext {
            cg.setShouldAntialias(true)
            cg.setAllowsAntialiasing(true)
            cg.setShouldSmoothFonts(true)
            cg.setShouldSubpixelPositionFonts(true)
        }

        // 1. Pixel-snapped 23×12pt native macOS battery shell on the left
        let bodyWidth: CGFloat = 23.0
        let bodyHeight: CGFloat = 12.0
        let capGap: CGFloat = 1.0
        let capWidth: CGFloat = 2.0
        let pctGap: CGFloat = 4.0
        let bodyX = floor(rect.minX)
        let bodyY = floor(rect.midY - bodyHeight / 2.0)
        let bodyRect = NSRect(x: bodyX, y: bodyY, width: bodyWidth, height: bodyHeight)

        // 2. Native macOS percentage text on the right of the battery graphic, optically centered
        let pctStr = "\(graphic.percent)%" as NSString
        let pctFont = batteryPercentFont()
        let pctAttrs: [NSAttributedString.Key: Any] = [
            .font: pctFont,
            .foregroundColor: strokeColor
        ]
        let pctX = floor(bodyRect.maxX + capGap + capWidth + pctGap)
        let pctY = rect.midY - pctFont.capHeight / 2.0 + pctFont.descender
        pctStr.draw(at: NSPoint(x: pctX, y: pctY), withAttributes: pctAttrs)

        let shellStrokeColor = strokeColor.withAlphaComponent(0.45)

        // Outer 1pt border centered on half-point (exact 2px crisp stroke on 2x Retina)
        let shellRect = bodyRect.insetBy(dx: 0.5, dy: 0.5)
        let shellPath = NSBezierPath(roundedRect: shellRect, xRadius: 3.2, yRadius: 3.2)
        shellPath.lineWidth = 1.0
        shellStrokeColor.setStroke()
        shellPath.stroke()

        // Positive terminal D-cap (flat left edge, smooth curved right dome)
        let capX = bodyRect.maxX + 1.0
        let capMidY = bodyRect.midY
        let capHalfH: CGFloat = 2.0
        let capPath = NSBezierPath()
        capPath.move(to: NSPoint(x: capX, y: capMidY - capHalfH))
        capPath.curve(
            to: NSPoint(x: capX, y: capMidY + capHalfH),
            controlPoint1: NSPoint(x: capX + 1.75, y: capMidY - capHalfH * 0.55),
            controlPoint2: NSPoint(x: capX + 1.75, y: capMidY + capHalfH * 0.55)
        )
        capPath.close()
        shellStrokeColor.setFill()
        capPath.fill()

        // 3. Inner charge bar with crisp 1pt breathing gap inside the 1pt border (2pt total inset)
        let innerRect = bodyRect.insetBy(dx: 2.0, dy: 2.0)
        let innerClip = NSBezierPath(roundedRect: innerRect, xRadius: 1.5, yRadius: 1.5)
        let ratio = CGFloat(max(0, min(100, graphic.percent))) / 100.0
        let fillWidth = ratio > 0 ? max(2.0, (innerRect.width * ratio).rounded(.toNearestOrAwayFromZero)) : 0

        if fillWidth > 0 {
            let fillRect = NSRect(x: innerRect.minX, y: innerRect.minY, width: fillWidth, height: innerRect.height)
            let fillPath = NSBezierPath(roundedRect: fillRect, xRadius: 1.2, yRadius: 1.2)
            NSGraphicsContext.saveGraphicsState()
            innerClip.addClip()
            (graphic.fillColor ?? defaultFillColor).setFill()
            fillPath.fill()
            NSGraphicsContext.restoreGraphicsState()
        }

        // 4. Centered charging bolt or plugged-in icon with native macOS destinationOut knockout
        if graphic.isCharging {
            let cx = bodyRect.midX
            let cy = bodyRect.midY
            let bolt = NSBezierPath()
            bolt.move(to: NSPoint(x: cx + 0.9, y: cy + 5.6))
            bolt.line(to: NSPoint(x: cx - 3.3, y: cy - 0.4))
            bolt.line(to: NSPoint(x: cx - 0.1, y: cy - 0.4))
            bolt.line(to: NSPoint(x: cx - 0.9, y: cy - 5.6))
            bolt.line(to: NSPoint(x: cx + 3.3, y: cy + 0.4))
            bolt.line(to: NSPoint(x: cx + 0.1, y: cy + 0.4))
            bolt.close()

            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current?.compositingOperation = .destinationOut
            bolt.lineWidth = 2.0
            bolt.lineJoinStyle = .round
            NSColor.black.setStroke()
            bolt.stroke()
            NSColor.black.setFill()
            bolt.fill()
            NSGraphicsContext.restoreGraphicsState()

            strokeColor.setFill()
            bolt.fill()
        } else if graphic.externalConnected {
            let cx = bodyRect.midX
            let cy = bodyRect.midY
            let parts: [NSBezierPath] = [
                NSBezierPath(roundedRect: NSRect(x: cx - 1.2, y: cy - 2.6, width: 3.8, height: 5.2), xRadius: 1.6, yRadius: 1.6),
                NSBezierPath(roundedRect: NSRect(x: cx - 4.0, y: cy + 0.6, width: 3.2, height: 1.1), xRadius: 0.5, yRadius: 0.5),
                NSBezierPath(roundedRect: NSRect(x: cx - 4.0, y: cy - 1.7, width: 3.2, height: 1.1), xRadius: 0.5, yRadius: 0.5),
                NSBezierPath(roundedRect: NSRect(x: cx + 2.2, y: cy - 0.65, width: 2.2, height: 1.3), xRadius: 0.6, yRadius: 0.6)
            ]

            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current?.compositingOperation = .destinationOut
            for part in parts {
                part.lineWidth = 2.0
                part.lineJoinStyle = .round
                NSColor.black.setStroke()
                part.stroke()
                NSColor.black.setFill()
                part.fill()
            }
            NSGraphicsContext.restoreGraphicsState()

            strokeColor.setFill()
            for part in parts {
                part.fill()
            }
        }
    }

    private func renderMenuBar() {
        guard let btn = statusItem.button else { return }
        let cells = activeCells()
        let stacked = SystemMonitorStore.shared.config.stackedMenuBar
        let hasColor = cells.contains { $0.alertColor != nil || $0.batteryGraphic?.fillColor != nil }
        let isTemplate = !hasColor
        let appearance = btn.effectiveAppearance
        let isDarkAppearance = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua

        btn.attributedTitle = NSAttributedString()
        btn.title = ""

        if !stacked {
            // Native Retina vector drawingHandler (renders at exact display backingScaleFactor: 2x / 3x)
            let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
            let labelFont = NSFont.systemFont(ofSize: 9.5, weight: .medium)
            let spacing: CGFloat = 8
            let hPad: CGFloat = 3
            let height: CGFloat = 24

            var widths: [CGFloat] = []
            for cell in cells {
                if let bat = cell.batteryGraphic {
                    widths.append(batteryIconSize(for: bat).width)
                } else {
                    let lw = ("\(cell.label) " as NSString).size(withAttributes: [.font: labelFont]).width
                    let vw = (cell.value as NSString).size(withAttributes: [.font: valueFont]).width
                    widths.append(ceil(lw + vw))
                }
            }
            let totalWidth = hPad * 2 + widths.reduce(0, +) + spacing * CGFloat(max(0, cells.count - 1))

            let image = NSImage(size: NSSize(width: totalWidth, height: height), flipped: false) { [weak self] _ in
                guard let self else { return false }
                appearance.performAsCurrentDrawingAppearance {
                    let primaryColor: NSColor = hasColor ? .labelColor : .black
                    let secondaryColor: NSColor = hasColor ? .secondaryLabelColor : NSColor.black.withAlphaComponent(0.65)

                    var x = hPad
                    for (idx, cell) in cells.enumerated() {
                        if let bat = cell.batteryGraphic {
                            let bSize = self.batteryIconSize(for: bat)
                            let iconRect = NSRect(
                                x: x,
                                y: (height - bSize.height) / 2.0,
                                width: bSize.width,
                                height: bSize.height
                            )
                            self.drawBatteryIcon(
                                in: iconRect,
                                graphic: bat,
                                strokeColor: primaryColor,
                                defaultFillColor: primaryColor,
                                isTemplate: isTemplate,
                                isDarkAppearance: isDarkAppearance
                            )
                        } else {
                            let valAttr: [NSAttributedString.Key: Any] = [
                                .font: valueFont,
                                .foregroundColor: cell.alertColor ?? primaryColor
                            ]
                            let vSize = (cell.value as NSString).size(withAttributes: valAttr)
                            let vy = (height - vSize.height) / 2.0

                            let lblAttr: [NSAttributedString.Key: Any] = [
                                .font: labelFont,
                                .foregroundColor: secondaryColor
                            ]
                            let lblStr = "\(cell.label) " as NSString
                            let lSize = lblStr.size(withAttributes: lblAttr)
                            let ly = (height - lSize.height) / 2.0
                            lblStr.draw(at: NSPoint(x: x, y: ly), withAttributes: lblAttr)
                            (cell.value as NSString).draw(at: NSPoint(x: x + lSize.width, y: vy), withAttributes: valAttr)
                        }
                        x += widths[idx] + spacing
                    }
                }
                return true
            }

            image.isTemplate = isTemplate
            btn.image = image
            statusItem.length = totalWidth
            return
        }

        // Stacked 2-row compact Retina vector drawingHandler (2x/3x native crispness)
        let labelFont = NSFont.systemFont(ofSize: 8.8, weight: .bold)
        let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 12.0, weight: .bold)
        let spacing: CGFloat = 8
        let hPad: CGFloat = 3

        var colWidths: [CGFloat] = []
        for cell in cells {
            if let bat = cell.batteryGraphic {
                colWidths.append(batteryIconSize(for: bat).width)
            } else {
                let lw = (cell.label as NSString).size(withAttributes: [.font: labelFont]).width
                let vw = (cell.value as NSString).size(withAttributes: [.font: valueFont]).width
                colWidths.append(ceil(max(lw, vw)))
            }
        }
        let totalWidth = hPad * 2 + colWidths.reduce(0, +) + spacing * CGFloat(max(0, cells.count - 1))
        let height: CGFloat = 24

        let image = NSImage(size: NSSize(width: totalWidth, height: height), flipped: false) { [weak self] _ in
            guard let self else { return false }
            appearance.performAsCurrentDrawingAppearance {
                let primaryColor: NSColor = hasColor ? .labelColor : .black
                let secondaryColor: NSColor = hasColor ? .secondaryLabelColor : NSColor.black.withAlphaComponent(0.68)

                // Optical vertical positions inside 24pt bar
                let labelY = 17.5 - labelFont.capHeight / 2.0 + labelFont.descender
                let valueY = 6.6 - valueFont.capHeight / 2.0 + valueFont.descender

                var x = hPad
                for (idx, cell) in cells.enumerated() {
                    let cw = colWidths[idx]

                    if let bat = cell.batteryGraphic {
                        let bSize = self.batteryIconSize(for: bat)
                        let bx = x + (cw - bSize.width) / 2.0
                        let by = (height - bSize.height) / 2.0
                        let iconRect = NSRect(x: bx, y: by, width: bSize.width, height: bSize.height)
                        self.drawBatteryIcon(
                            in: iconRect,
                            graphic: bat,
                            strokeColor: primaryColor,
                            defaultFillColor: primaryColor,
                            isTemplate: isTemplate,
                            isDarkAppearance: isDarkAppearance
                        )
                    } else {
                        let labelAttr: [NSAttributedString.Key: Any] = [
                            .font: labelFont,
                            .foregroundColor: secondaryColor
                        ]
                        let lSize = (cell.label as NSString).size(withAttributes: labelAttr)
                        let lx = x + (cw - lSize.width) / 2.0
                        (cell.label as NSString).draw(at: NSPoint(x: lx, y: labelY), withAttributes: labelAttr)

                        let valueAttr: [NSAttributedString.Key: Any] = [
                            .font: valueFont,
                            .foregroundColor: cell.alertColor ?? primaryColor
                        ]
                        let vSize = (cell.value as NSString).size(withAttributes: valueAttr)
                        let vx = x + (cw - vSize.width) / 2.0
                        (cell.value as NSString).draw(at: NSPoint(x: vx, y: valueY), withAttributes: valueAttr)
                    }

                    x += cw + spacing
                }
            }
            return true
        }

        image.isTemplate = isTemplate
        btn.image = image
        statusItem.length = totalWidth
    }

    // MARK: - Interaction

    @objc private func handleClick() {
        if let event = NSApp.currentEvent, event.type == .rightMouseDown {
            closePopover()
            showQuickFanMenu()
            return
        }

        let now = ProcessInfo.processInfo.systemUptime
        if panel.isShown {
            closePopover()
            return
        }
        if now - panel.lastGlobalCloseTime < 0.08 { return }
        openPopover()
    }

    private func showQuickFanMenu() {
        let menu = NSMenu()
        let snap = SystemMonitorStore.shared.snapshot
        if let rpm = snap.fanRPM {
            let header = NSMenuItem(title: "风扇转速：\(rpm) RPM（\(snap.fanIsManual ? "手动" : "自动")）", action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            menu.addItem(.separator())

            let active = FanControlPreset.matching(isManual: snap.fanIsManual, targetRPM: snap.fanTargetRPM, maxRPM: snap.fanMaxRPM)
            for preset in FanControlPreset.allCases {
                let item = NSMenuItem(title: preset.title, action: #selector(selectQuickPreset(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = preset.rawValue
                item.state = (preset == active) ? .on : .off
                menu.addItem(item)
            }
        } else {
            let noFan = NSMenuItem(title: "无风扇设备", action: nil, keyEquivalent: "")
            noFan.isEnabled = false
            menu.addItem(noFan)
        }
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func selectQuickPreset(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let preset = FanControlPreset(rawValue: raw) else { return }
        FanController.shared.applyPreset(preset) { _, _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                SystemMonitorStore.shared.sampleNow(allMetrics: true)
            }
        }
    }

    private func fittedSize() -> NSSize {
        if measuredHeight > 1 {
            return NSSize(width: 324, height: measuredHeight)
        }
        hosting.view.layoutSubtreeIfNeeded()
        let fitted = hosting.sizeThatFits(in: NSSize(width: 324, height: 900))
        return NSSize(width: 324, height: max(220, ceil(fitted.height)))
    }

    private func updatePopoverSize() {
        hosting.view.layoutSubtreeIfNeeded()
        let fitted = hosting.sizeThatFits(in: NSSize(width: 324, height: 900))
        let h = max(measuredHeight, max(220, ceil(fitted.height)))
        panel.updateSize(NSSize(width: 324, height: h))
    }

    private func openPopover() {
        guard let btn = statusItem.button else { return }
        onWillOpen?()
        panel.show(relativeTo: btn, size: fittedSize())

        DispatchQueue.main.async { [weak self] in
            SystemMonitorStore.shared.isPopoverOpen = true
            self?.updatePopoverSize()
        }
    }

    func closePopover() {
        SystemMonitorStore.shared.isPopoverOpen = false
        panel.closePanel()
    }
}
