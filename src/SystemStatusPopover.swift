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
                    HStack {
                        Text("菜单栏显示项与顺序（从左到右）")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(.secondary)
                        Spacer()
                        if store.config.metricOrder != MenuBarMetricKind.allCases {
                            Button("重置顺序") {
                                store.config.resetMetricOrder()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.accentColor)
                        }
                    }

                    VStack(spacing: 4) {
                        ForEach(Array(store.config.metricOrder.enumerated()), id: \.element.id) { idx, kind in
                            let enabled = store.config.isEnabled(kind)
                            HStack(spacing: 6) {
                                Button {
                                    store.config.setEnabled(!enabled, for: kind)
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: enabled ? "checkmark.circle.fill" : "circle")
                                            .font(.system(size: 11))
                                            .foregroundColor(enabled ? .accentColor : .secondary)
                                        Text(kind.label)
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundColor(enabled ? .primary : .secondary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                HStack(spacing: 2) {
                                    Button {
                                        store.config.moveMetric(kind, by: -1)
                                    } label: {
                                        Image(systemName: "chevron.up")
                                            .font(.system(size: 9.5, weight: .semibold))
                                            .frame(width: 20, height: 18)
                                            .background(Color.primary.opacity(idx == 0 ? 0.02 : 0.06))
                                            .foregroundColor(idx == 0 ? .secondary.opacity(0.35) : .secondary)
                                            .cornerRadius(4)
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(idx == 0)

                                    Button {
                                        store.config.moveMetric(kind, by: 1)
                                    } label: {
                                        Image(systemName: "chevron.down")
                                            .font(.system(size: 9.5, weight: .semibold))
                                            .frame(width: 20, height: 18)
                                            .background(Color.primary.opacity(idx == store.config.metricOrder.count - 1 ? 0.02 : 0.06))
                                            .foregroundColor(idx == store.config.metricOrder.count - 1 ? .secondary.opacity(0.35) : .secondary)
                                            .cornerRadius(4)
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(idx == store.config.metricOrder.count - 1)
                                }
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(RoundedRectangle(cornerRadius: 5).fill(enabled ? Color.accentColor.opacity(0.08) : Color.primary.opacity(0.03)))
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

                let memSub = String(format: "%.1f / %.0f GB", snap.memoryUsedGB, snap.memoryTotalGB)
                    + (store.memoryPressure.label.map { " · \($0)" } ?? "")
                let memTint: Color = store.memoryPressure == .critical
                    ? .red
                    : (store.memoryPressure == .warning ? .orange : loadColor(percent: snap.memoryPercent, warn: 75, high: 88, normal: .purple))
                metricCard(
                    icon: "memorychip",
                    title: "内存",
                    value: "\(snap.memoryPercent)%",
                    subtitle: memSub,
                    tint: memTint,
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

            // Battery depth & Power Mode bar (when battery present)
            if snap.batteryPercent != nil {
                VStack(spacing: 6) {
                    HStack(spacing: 8) {
                        if snap.batteryHealthPercent > 0 {
                            Label("健康 \(snap.batteryHealthPercent)%", systemImage: "heart.fill")
                                .font(.system(size: 10.5))
                                .foregroundColor(.secondary)
                        }
                        if snap.batteryCycleCount > 0 {
                            Text("循环 \(snap.batteryCycleCount) 次")
                                .font(.system(size: 10.5))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        if snap.systemLoadWatts > 0.5 {
                            Text("整机 \(MetricFormatters.formatWatts(snap.systemLoadWatts))")
                                .font(.system(size: 10.5, weight: .medium))
                                .monospacedDigit()
                                .foregroundColor(.secondary)
                        }
                    }

                    HStack(spacing: 6) {
                        Text("电源模式")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                        Spacer()
                        ForEach(FanController.PowerMode.allCases) { mode in
                            let isActive = (mode == .low && store.isLowPowerMode)
                            Button(mode.label) {
                                fan.setPowerMode(mode) { _, _ in
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                        store.sampleNow(allMetrics: true)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .disabled(fan.isBusy)
                            .font(.system(size: 10.5, weight: .medium))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(
                                RoundedRectangle(cornerRadius: 5)
                                    .fill(isActive ? Color.orange.opacity(0.22) : Color.primary.opacity(0.06))
                            )
                            .foregroundColor(isActive ? .orange : .primary)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 9).fill(Color.primary.opacity(0.05)))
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

final class SystemStatusMenuController: NSObject {
    private let statusItem: NSStatusItem
    private let panel: GlassPopoverPanel
    private let hosting: NSHostingController<SystemStatusPopoverView>
    var onWillOpen: (() -> Void)?

    override init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = "com.local.mackit.sysmonitor"

        hosting = NSHostingController(rootView: SystemStatusPopoverView())
        hosting.sizingOptions = [.preferredContentSize]
        panel = GlassPopoverPanel(contentViewController: hosting)

        super.init()
        panel.onClose = {
            SystemMonitorStore.shared.isPopoverOpen = false
        }
        hosting.rootView = SystemStatusPopoverView { [weak self] in
            self?.updatePopoverSize()
        }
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
        let powerLabel: String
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
                    if snap.batteryIsCharging || snap.batteryExternalConnected {
                        fillColor = .systemGreen
                    } else if isLowPower {
                        fillColor = .systemYellow
                    } else if batPct <= 20 {
                        fillColor = .systemRed
                    } else {
                        fillColor = nil
                    }
                    let powerLabel: String
                    if snap.batteryIsCharging {
                        let w = snap.batteryPowerWatts > 0.4 ? snap.batteryPowerWatts : snap.systemPowerInWatts
                        powerLabel = w >= 0.5 ? "\(Int(w.rounded()))W" : "CHG"
                    } else if snap.batteryExternalConnected {
                        powerLabel = snap.systemPowerInWatts >= 0.5 ? "\(Int(snap.systemPowerInWatts.rounded()))W" : "AC"
                    } else {
                        let w = abs(snap.batteryPowerWatts)
                        powerLabel = w >= 0.5 ? "\(Int(w.rounded()))W" : "0W"
                    }
                    let textColor: NSColor? = (batPct <= 20 && !snap.batteryIsCharging && !snap.batteryExternalConnected) ? .systemRed : nil
                    cells.append(BarCell(
                        label: "",
                        value: "\(batPct)%",
                        alertColor: textColor,
                        batteryGraphic: BatteryGraphic(
                            percent: batPct,
                            isCharging: snap.batteryIsCharging,
                            externalConnected: snap.batteryExternalConnected,
                            fillColor: fillColor,
                            powerLabel: powerLabel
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

    private func batteryIconSize(for graphic: BatteryGraphic) -> NSSize {
        NSSize(width: 24.0, height: 24.0)
    }

    private func roundedMonospacedFont(size: CGFloat, weight: NSFont.Weight) -> NSFont {
        let base = NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
        if let desc = base.fontDescriptor.withDesign(.rounded),
           let rounded = NSFont(descriptor: desc, size: size) {
            return rounded
        }
        return base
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

        // Dynamic-gap Status Trio ring: top & bottom arc gaps are computed from the actual
        // measured ink width of the percentage and wattage strings so glyphs never touch the arcs.
        let lineWidth: CGFloat = 2.1
        let radius: CGFloat = 9.8
        let center = NSPoint(x: rect.midX, y: rect.midY)
        let ratio = CGFloat(max(0, min(100, graphic.percent))) / 100.0
        let activeColor = graphic.fillColor ?? defaultFillColor
        let trackColor = strokeColor.withAlphaComponent(0.24)

        // Prepare top percentage text
        let numStr = "\(graphic.percent)" as NSString
        let numFontSize: CGFloat = graphic.percent >= 100 ? 7.2 : 8.4
        let numFont = roundedMonospacedFont(size: numFontSize, weight: .bold)
        let numAttrs: [NSAttributedString.Key: Any] = [
            .font: numFont,
            .foregroundColor: strokeColor,
            .kern: -0.35
        ]
        let numSize = numStr.size(withAttributes: numAttrs)

        // Prepare bottom wattage text
        let pwrStr = graphic.powerLabel as NSString
        let pwrFontSize: CGFloat = graphic.powerLabel.count >= 4 ? 6.0 : 6.6
        let pwrFont = roundedMonospacedFont(size: pwrFontSize, weight: .bold)
        let pwrAttrs: [NSAttributedString.Key: Any] = [
            .font: pwrFont,
            .foregroundColor: strokeColor.withAlphaComponent(0.88),
            .kern: -0.3
        ]
        let pwrSize = pwrStr.length > 0 ? pwrStr.size(withAttributes: pwrAttrs) : .zero

        // Compute guaranteed non-overlapping half-gap angles from measured text widths
        let clearance: CGFloat = 1.35
        let topHalfChord = min(radius * 0.86, numSize.width / 2.0 + lineWidth / 2.0 + clearance)
        let topHalfGap = asin(topHalfChord / radius) * 180.0 / .pi

        let bottomHalfChord = pwrStr.length > 0
            ? min(radius * 0.86, pwrSize.width / 2.0 + lineWidth / 2.0 + clearance)
            : (radius * 0.55)
        let bottomHalfGap = asin(bottomHalfChord / radius) * 180.0 / .pi

        let leftStart: CGFloat = 270.0 - bottomHalfGap
        let leftEnd: CGFloat = 90.0 + topHalfGap
        let leftSpan: CGFloat = max(12.0, leftStart - leftEnd)

        let rightStart: CGFloat = 90.0 - topHalfGap
        let rightEnd: CGFloat = -90.0 + bottomHalfGap
        let rightSpan: CGFloat = max(12.0, rightStart - rightEnd)

        // 1. Background tracks (left + right arcs)
        for (s, e) in [(leftStart, leftEnd), (rightStart, rightEnd)] {
            let p = NSBezierPath()
            p.appendArc(withCenter: center, radius: radius, startAngle: s, endAngle: e, clockwise: true)
            p.lineWidth = lineWidth
            p.lineCapStyle = .round
            trackColor.setStroke()
            p.stroke()
        }

        // 2. Foreground progress arcs (0..50% fills left arc, 50..100% continues on right arc)
        if ratio > 0 {
            let leftRatio = min(1.0, ratio / 0.5)
            let pLeft = NSBezierPath()
            pLeft.appendArc(
                withCenter: center,
                radius: radius,
                startAngle: leftStart,
                endAngle: leftStart - max(3.0, leftSpan * leftRatio),
                clockwise: true
            )
            pLeft.lineWidth = lineWidth
            pLeft.lineCapStyle = .round
            activeColor.setStroke()
            pLeft.stroke()

            if ratio > 0.5 {
                let rightRatio = min(1.0, (ratio - 0.5) / 0.5)
                let pRight = NSBezierPath()
                pRight.appendArc(
                    withCenter: center,
                    radius: radius,
                    startAngle: rightStart,
                    endAngle: rightStart - max(3.0, rightSpan * rightRatio),
                    clockwise: true
                )
                pRight.lineWidth = lineWidth
                pRight.lineCapStyle = .round
                activeColor.setStroke()
                pRight.stroke()
            }
        }

        // 3. Bold percentage digits sitting cleanly in the 12 o'clock top gap
        let tx = center.x - numSize.width / 2.0
        let topGapCenterY = rect.maxY - 3.3
        let ty = topGapCenterY - numFont.capHeight / 2.0 + numFont.descender
        numStr.draw(at: NSPoint(x: tx, y: ty), withAttributes: numAttrs)

        // 4. Clean center indicator when charging or plugged in
        if graphic.isCharging || graphic.externalConnected {
            let cx = center.x
            let cy = center.y
            let h: CGFloat = 7.0
            let w: CGFloat = 4.2
            let bolt = NSBezierPath()
            bolt.move(to: NSPoint(x: cx + w * 0.16, y: cy + h * 0.50))
            bolt.line(to: NSPoint(x: cx - w * 0.50, y: cy - h * 0.04))
            bolt.line(to: NSPoint(x: cx + w * 0.04, y: cy - h * 0.04))
            bolt.line(to: NSPoint(x: cx - w * 0.16, y: cy - h * 0.50))
            bolt.line(to: NSPoint(x: cx + w * 0.50, y: cy + h * 0.06))
            bolt.line(to: NSPoint(x: cx - w * 0.04, y: cy + h * 0.06))
            bolt.close()
            activeColor.setFill()
            bolt.fill()
        }

        // 5. Real-time wattage label nestled cleanly in the open bottom 6 o'clock mouth
        if pwrStr.length > 0 {
            let px = center.x - pwrSize.width / 2.0
            let bottomCenterY = rect.minY + 3.2
            let py = bottomCenterY - pwrFont.capHeight / 2.0 + pwrFont.descender
            pwrStr.draw(at: NSPoint(x: px, y: py), withAttributes: pwrAttrs)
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
        hosting.view.layoutSubtreeIfNeeded()
        let fitted = hosting.sizeThatFits(in: NSSize(width: 316, height: 900))
        return NSSize(width: 316, height: max(280, ceil(fitted.height)))
    }

    private func updatePopoverSize() {
        panel.updateSize(fittedSize())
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
