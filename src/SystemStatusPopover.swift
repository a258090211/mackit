import Cocoa
import SwiftUI

// MARK: - Mini Bar Sparkline

private struct MiniBarChart: View {
    let values: [Double]
    let tint: Color

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            let count = SystemMetricsCollector.historyCapacity
            let padded = Array(repeating: 0.0, count: max(0, count - values.count)) + values
            ForEach(0..<padded.count, id: \.self) { idx in
                let v = max(0.08, min(1.0, padded[idx]))
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(tint.opacity(idx == padded.count - 1 ? 0.95 : 0.45))
                    .frame(maxWidth: .infinity)
                    .frame(height: max(2, 18 * v))
            }
        }
        .frame(height: 18, alignment: .bottom)
    }
}

// MARK: - Popover SwiftUI View

struct SystemStatusPopoverView: View {
    @ObservedObject var store = SystemMonitorStore.shared
    @ObservedObject var fan = FanController.shared
    var onSizeMayChange: () -> Void = {}

    @State private var sliderRPM: Double = 3500
    @State private var isDraggingRPM: Bool = false
    @State private var showDisplaySettings: Bool = false

    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        let snap = store.snapshot

        VStack(spacing: 10) {
            // Header
            HStack {
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.accentColor)
                Text("系统监控")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()

                Button {
                    showDisplaySettings.toggle()
                    DispatchQueue.main.async { onSizeMayChange() }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "menubar.rectangle")
                            .font(.system(size: 10.5))
                        Text("状态栏")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(showDisplaySettings ? Color.accentColor.opacity(0.2) : Color.primary.opacity(0.07))
                    .foregroundColor(showDisplaySettings ? .accentColor : .primary)
                    .cornerRadius(5)
                }
                .buttonStyle(.plain)
            }

            // Optional Menu Bar Display Settings Drawer
            if showDisplaySettings {
                VStack(alignment: .leading, spacing: 8) {
                    Text("菜单栏显示项")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(.secondary)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 56), spacing: 6)], spacing: 6) {
                        togglePill("CPU", isOn: $store.config.showCPU)
                        togglePill("内存", isOn: $store.config.showMemory)
                        togglePill("温度", isOn: $store.config.showTemperature)
                        togglePill("风扇", isOn: $store.config.showFan)
                        togglePill("电池", isOn: $store.config.showBattery)
                        togglePill("GPU", isOn: $store.config.showGPU)
                        togglePill("磁盘", isOn: $store.config.showDisk)
                        togglePill("网速", isOn: $store.config.showNetwork)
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
                .background(RoundedRectangle(cornerRadius: 9).fill(Color.primary.opacity(0.05)))
            }

            // Metrics Grid
            LazyVGrid(columns: columns, spacing: 8) {
                metricCard(
                    icon: "cpu",
                    title: "CPU",
                    value: "\(snap.cpuPercent)%",
                    subtitle: snap.cpuPercent >= 80 ? "高负载" : "正常",
                    tint: loadColor(percent: snap.cpuPercent, warn: 70, high: 88, normal: .blue),
                    history: snap.cpuHistory
                )

                metricCard(
                    icon: "memorychip",
                    title: "内存",
                    value: "\(snap.memoryPercent)%",
                    subtitle: String(format: "%.1f / %.0f GB", snap.memoryUsedGB, snap.memoryTotalGB),
                    tint: loadColor(percent: snap.memoryPercent, warn: 75, high: 88, normal: .purple),
                    history: snap.memoryHistory
                )

                if let temp = snap.temperatureCelsius {
                    let tempInt = Int(temp.rounded())
                    metricCard(
                        icon: "thermometer.medium",
                        title: "芯片温度",
                        value: "\(tempInt)°C",
                        subtitle: tempInt >= 85 ? "偏高" : (tempInt >= 70 ? "温热" : "凉爽"),
                        tint: loadColor(percent: tempInt, warn: 72, high: 85, normal: .teal),
                        history: snap.tempHistory
                    )
                }

                if let gpu = snap.gpuPercent {
                    metricCard(
                        icon: "gpu",
                        title: "GPU",
                        value: "\(gpu)%",
                        subtitle: gpu >= 75 ? "高占用" : "空闲/正常",
                        tint: loadColor(percent: gpu, warn: 70, high: 88, normal: .indigo),
                        history: snap.gpuHistory
                    )
                }

                metricCard(
                    icon: "internaldrive",
                    title: "磁盘",
                    value: "\(snap.diskUsedPercent)%",
                    subtitle: String(format: "剩余 %.0f GB", snap.diskFreeGB),
                    tint: loadColor(percent: snap.diskUsedPercent, warn: 80, high: 92, normal: .mint),
                    history: snap.diskHistory
                )

                metricCard(
                    icon: "network",
                    title: "网络",
                    value: "↓\(MetricFormatters.formatRate(snap.netDownBytesPerSec))",
                    subtitle: "↑ \(MetricFormatters.formatRate(snap.netUpBytesPerSec))/s",
                    tint: .cyan,
                    history: snap.netHistory
                )

                if let batPct = snap.batteryPercent {
                    let batIcon = snap.batteryExternalConnected
                        ? "battery.100.bolt"
                        : (batPct <= 20 ? "battery.25" : (batPct <= 60 ? "battery.50" : "battery.100"))
                    let batTint: Color = snap.batteryIsCharging
                        ? .green
                        : (batPct <= 10 ? .red : (batPct <= 20 ? .orange : .green))
                    let batSubtitle: String = {
                        if snap.batteryIsCharging {
                            let chg = MetricFormatters.formatWatts(snap.batteryPowerWatts, signed: true)
                            if snap.systemPowerInWatts > 0.5 {
                                return "充 \(chg) · 供 \(MetricFormatters.formatWatts(snap.systemPowerInWatts))"
                            }
                            return snap.adapterMaxWatts > 0 ? "充电 \(chg) / \(snap.adapterMaxWatts)W" : "充电 \(chg)"
                        } else if snap.batteryExternalConnected {
                            let inW = snap.systemPowerInWatts > 0.5 ? MetricFormatters.formatWatts(snap.systemPowerInWatts) : "0W"
                            let cap = snap.adapterMaxWatts > 0 ? " / \(snap.adapterMaxWatts)W" : ""
                            return (snap.batteryFullyCharged ? "已满 · " : "电源 · ") + "供 \(inW)\(cap)"
                        } else {
                            return "放电 \(MetricFormatters.formatWatts(snap.batteryPowerWatts, signed: true))"
                        }
                    }()
                    metricCard(
                        icon: batIcon,
                        title: "电池",
                        value: "\(batPct)%",
                        subtitle: batSubtitle,
                        tint: batTint,
                        history: snap.batteryHistory
                    )
                }
            }

            // Fan Control Section (shown if hardware has fans)
            if let rpm = snap.fanRPM {
                fanControlCard(snap: snap, rpm: rpm)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "fan.slash")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                    Text("当前设备未检测到物理风扇（无风扇机型）")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 9).fill(Color.primary.opacity(0.04)))
            }
        }
        .padding(14)
        .frame(width: 316)
        .fixedSize(horizontal: false, vertical: true)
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

    private func fanControlCard(snap: SystemMetricsCollector.Snapshot, rpm: Int) -> some View {
        let activePreset = FanControlPreset.matching(
            isManual: snap.fanIsManual,
            targetRPM: snap.fanTargetRPM,
            maxRPM: snap.fanMaxRPM
        )

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "fanblades.fill")
                    .font(.system(size: 12))
                    .foregroundColor(snap.fanIsManual ? .orange : .blue)
                Text("风扇控制")
                    .font(.system(size: 11.5, weight: .semibold))

                Text(snap.fanIsManual ? "手动" : "自动")
                    .font(.system(size: 9.5, weight: .semibold))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background((snap.fanIsManual ? Color.orange : Color.green).opacity(0.18))
                    .foregroundColor(snap.fanIsManual ? .orange : .green)
                    .cornerRadius(4)

                Spacer()

                Text("\(rpm) RPM")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
            }

            // 5 Presets
            HStack(spacing: 5) {
                ForEach(FanControlPreset.allCases) { preset in
                    let isSelected = (preset == activePreset)
                    Button {
                        applyPreset(preset)
                    } label: {
                        Text(preset.shortLabel)
                            .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4.5)
                            .background(
                                isSelected
                                    ? (preset == .auto ? Color.accentColor.opacity(0.22) : Color.orange.opacity(0.24))
                                    : Color.primary.opacity(0.06)
                            )
                            .foregroundColor(
                                isSelected
                                    ? (preset == .auto ? .accentColor : .orange)
                                    : .primary
                            )
                            .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                    .disabled(fan.isBusy)
                }
            }

            // Custom RPM Slider
            HStack(spacing: 8) {
                Text("自定义")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)

                Slider(
                    value: $sliderRPM,
                    in: snap.fanMinRPM...max(snap.fanMinRPM + 500, snap.fanMaxRPM),
                    step: 100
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
                .controlSize(.mini)
                .disabled(fan.isBusy)

                Text("\(Int(sliderRPM.rounded()))")
                    .font(.system(size: 10.5, design: .monospaced))
                    .monospacedDigit()
                    .foregroundColor(.secondary)
                    .frame(width: 38, alignment: .trailing)
            }

            // Auth status / Error row
            HStack(spacing: 6) {
                if fan.isBusy {
                    ProgressView()
                        .controlSize(.mini)
                    Text("正在写入 SMC…")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                } else if let err = fan.lastError {
                    Text(err)
                        .font(.system(size: 10))
                        .foregroundColor(.orange)
                        .lineLimit(1)
                } else if fan.isAuthorized {
                    Image(systemName: "checkmark.shield.fill")
                        .font(.system(size: 10))
                        .foregroundColor(.green)
                    Text("已免密授权")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                } else {
                    Text("首次调速需一次性管理员授权")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }

                Spacer()

                if !fan.isAuthorized {
                    Button("授权免密") {
                        fan.installPasswordlessHelper { _, _ in
                            store.sampleNow(allMetrics: true)
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Color.accentColor.opacity(0.18))
                    .foregroundColor(.accentColor)
                    .cornerRadius(5)
                    .disabled(fan.isBusy)
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
    }

    private func applyPreset(_ preset: FanControlPreset) {
        fan.applyPreset(preset) { _, _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                store.sampleNow(allMetrics: true)
            }
        }
    }

    private func metricCard(
        icon: String,
        title: String,
        value: String,
        subtitle: String,
        tint: Color,
        history: [Double]
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10.5))
                    .foregroundColor(tint)
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(.secondary)
                Spacer()
                Text(value)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
            }

            MiniBarChart(values: history, tint: tint)

            Text(subtitle)
                .font(.system(size: 9.5))
                .foregroundColor(.secondary)
                .lineLimit(1)
        }
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color.primary.opacity(0.05)))
    }

    private func togglePill(_ title: String, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            Text(title)
                .font(.system(size: 10.5, weight: isOn.wrappedValue ? .semibold : .regular))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 3.5)
                .background(isOn.wrappedValue ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.06))
                .foregroundColor(isOn.wrappedValue ? .accentColor : .secondary)
                .cornerRadius(5)
        }
        .buttonStyle(.plain)
    }

    private func loadColor(percent: Int, warn: Int, high: Int, normal: Color) -> Color {
        if percent >= high { return .red }
        if percent >= warn { return .orange }
        return normal
    }
}

// MARK: - Menu Bar Controller

final class SystemStatusMenuController: NSObject, NSPopoverDelegate {
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private let hosting: NSHostingController<SystemStatusPopoverView>
    private var globalMonitor: Any?
    private var lastGlobalCloseTime: TimeInterval = 0
    var onWillOpen: (() -> Void)?

    override init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = "com.local.mackit.sysmonitor"

        popover = NSPopover()
        popover.behavior = .applicationDefined
        popover.animates = false

        hosting = NSHostingController(rootView: SystemStatusPopoverView())
        hosting.sizingOptions = [.preferredContentSize]

        super.init()
        popover.delegate = self
        hosting.rootView = SystemStatusPopoverView { [weak self] in
            self?.updatePopoverSize()
        }
        popover.contentViewController = hosting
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

    private struct BarCell {
        let label: String
        let value: String
        let alertColor: NSColor?
        var valueFirstInSingleLine: Bool = false
    }

    private func activeCells() -> [BarCell] {
        let store = SystemMonitorStore.shared
        let cfg = store.config
        let snap = store.snapshot
        var cells: [BarCell] = []

        if cfg.showCPU {
            let color: NSColor? = snap.cpuPercent >= 88 ? .systemRed : (snap.cpuPercent >= 72 ? .systemOrange : nil)
            cells.append(BarCell(label: "CPU", value: "\(snap.cpuPercent)%", alertColor: color))
        }
        if cfg.showMemory {
            let color: NSColor? = snap.memoryPercent >= 88 ? .systemRed : (snap.memoryPercent >= 78 ? .systemOrange : nil)
            cells.append(BarCell(label: "MEM", value: "\(snap.memoryPercent)%", alertColor: color))
        }
        if cfg.showTemperature, let temp = snap.temperatureCelsius {
            let t = Int(temp.rounded())
            let color: NSColor? = t >= 85 ? .systemRed : (t >= 72 ? .systemOrange : nil)
            cells.append(BarCell(label: "TMP", value: "\(t)°", alertColor: color))
        }
        if cfg.showFan, let rpm = snap.fanRPM {
            let text = snap.fanIsManual ? "M\(MetricFormatters.formatRPM(rpm))" : MetricFormatters.formatRPM(rpm)
            cells.append(BarCell(label: "FAN", value: text, alertColor: snap.fanIsManual ? .systemOrange : nil))
        }
        if cfg.showBattery, let batPct = snap.batteryPercent {
            let primaryPct = snap.batteryExternalConnected ? "⚡\(batPct)%" : "\(batPct)%"
            let secondaryPower: String
            if snap.batteryIsCharging {
                let w = snap.batteryPowerWatts > 0.2 ? snap.batteryPowerWatts : snap.systemPowerInWatts
                secondaryPower = MetricFormatters.formatWatts(w, signed: true)
            } else if snap.batteryExternalConnected {
                secondaryPower = snap.systemPowerInWatts > 0.2 ? MetricFormatters.formatWatts(snap.systemPowerInWatts) : "BAT"
            } else {
                secondaryPower = MetricFormatters.formatWatts(snap.batteryPowerWatts, signed: true)
            }
            let color: NSColor? = snap.batteryIsCharging
                ? .systemGreen
                : (batPct <= 10 ? .systemRed : (batPct <= 20 ? .systemOrange : nil))
            cells.append(BarCell(
                label: secondaryPower,
                value: primaryPct,
                alertColor: color,
                valueFirstInSingleLine: true
            ))
        }
        if cfg.showGPU, let gpu = snap.gpuPercent {
            let color: NSColor? = gpu >= 88 ? .systemRed : (gpu >= 72 ? .systemOrange : nil)
            cells.append(BarCell(label: "GPU", value: "\(gpu)%", alertColor: color))
        }
        if cfg.showDisk {
            let color: NSColor? = snap.diskUsedPercent >= 92 ? .systemRed : (snap.diskUsedPercent >= 82 ? .systemOrange : nil)
            cells.append(BarCell(label: "DSK", value: "\(snap.diskUsedPercent)%", alertColor: color))
        }
        if cfg.showNetwork {
            cells.append(BarCell(label: "NET", value: "↓\(MetricFormatters.formatRate(snap.netDownBytesPerSec))", alertColor: nil))
        }

        if cells.isEmpty {
            cells.append(BarCell(label: "CPU", value: "\(snap.cpuPercent)%", alertColor: nil))
        }
        return cells
    }

    private func renderMenuBar() {
        guard let btn = statusItem.button else { return }
        let cells = activeCells()
        let stacked = SystemMonitorStore.shared.config.stackedMenuBar

        if !stacked {
            btn.image = nil
            let result = NSMutableAttributedString()
            let normalFont = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
            let labelFont = NSFont.systemFont(ofSize: 9.5, weight: .medium)

            for (idx, cell) in cells.enumerated() {
                if idx > 0 {
                    result.append(NSAttributedString(string: "  ", attributes: [.font: normalFont]))
                }
                var valAttrs: [NSAttributedString.Key: Any] = [.font: normalFont]
                if let c = cell.alertColor {
                    valAttrs[.foregroundColor] = c
                }
                let lblAttrs: [NSAttributedString.Key: Any] = [
                    .font: labelFont,
                    .foregroundColor: NSColor.secondaryLabelColor
                ]
                if cell.valueFirstInSingleLine {
                    result.append(NSAttributedString(string: cell.value, attributes: valAttrs))
                    result.append(NSAttributedString(string: " \(cell.label)", attributes: lblAttrs))
                } else {
                    result.append(NSAttributedString(string: "\(cell.label) ", attributes: lblAttrs))
                    result.append(NSAttributedString(string: cell.value, attributes: valAttrs))
                }
            }
            btn.attributedTitle = result
            statusItem.length = NSStatusItem.variableLength
            return
        }

        // Stacked 2-row compact Retina image (top: tiny label, bottom: bold monospaced value)
        btn.attributedTitle = NSAttributedString()
        btn.title = ""
        let labelFont = NSFont.systemFont(ofSize: 7.5, weight: .semibold)
        let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 10.0, weight: .semibold)
        let spacing: CGFloat = 7
        let hPad: CGFloat = 3

        var colWidths: [CGFloat] = []
        for cell in cells {
            let lw = (cell.label as NSString).size(withAttributes: [.font: labelFont]).width
            let vw = (cell.value as NSString).size(withAttributes: [.font: valueFont]).width
            colWidths.append(ceil(max(lw, vw)))
        }
        let totalWidth = hPad * 2 + colWidths.reduce(0, +) + spacing * CGFloat(max(0, cells.count - 1))
        let height: CGFloat = 22

        let hasAlertColor = cells.contains { $0.alertColor != nil }
        let image = NSImage(size: NSSize(width: totalWidth, height: height))

        btn.effectiveAppearance.performAsCurrentDrawingAppearance {
            image.lockFocus()
            let primaryColor: NSColor = hasAlertColor ? .labelColor : .black
            let secondaryColor: NSColor = hasAlertColor ? .secondaryLabelColor : NSColor.black.withAlphaComponent(0.65)

            var x = hPad
            for (idx, cell) in cells.enumerated() {
                let cw = colWidths[idx]

                let labelAttr: [NSAttributedString.Key: Any] = [
                    .font: labelFont,
                    .foregroundColor: secondaryColor
                ]
                let lSize = (cell.label as NSString).size(withAttributes: labelAttr)
                let lx = x + (cw - lSize.width) / 2
                (cell.label as NSString).draw(at: NSPoint(x: lx, y: 11.5), withAttributes: labelAttr)

                let valueAttr: [NSAttributedString.Key: Any] = [
                    .font: valueFont,
                    .foregroundColor: cell.alertColor ?? primaryColor
                ]
                let vSize = (cell.value as NSString).size(withAttributes: valueAttr)
                let vx = x + (cw - vSize.width) / 2
                (cell.value as NSString).draw(at: NSPoint(x: vx, y: 1.0), withAttributes: valueAttr)

                x += cw + spacing
            }
            image.unlockFocus()
        }

        // Template mode adapts automatically to light/dark menu bars when no warning color is active
        image.isTemplate = !hasAlertColor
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
        if popover.isShown {
            closePopover()
            return
        }
        if now - lastGlobalCloseTime < 0.08 { return }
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

    private func updatePopoverSize() {
        hosting.view.layoutSubtreeIfNeeded()
        let fitted = hosting.sizeThatFits(in: NSSize(width: 316, height: 900))
        let size = NSSize(width: 316, height: max(280, ceil(fitted.height)))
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
            SystemMonitorStore.shared.isPopoverOpen = true
            self?.updatePopoverSize()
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
        SystemMonitorStore.shared.isPopoverOpen = false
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
