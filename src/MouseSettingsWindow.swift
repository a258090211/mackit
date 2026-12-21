import Carbon
import Cocoa
import SwiftUI
import UniformTypeIdentifiers

struct MouseSettingsInlineView: View {
    @ObservedObject var engine = MouseFixEngine.shared
    var onClosePopover: () -> Void
    var onSizeMayChange: () -> Void

    @State private var selectedTab: Int = 0
    @State private var hasAccessibility: Bool = MouseFixEngine.shared.hasAccessibilityPermission
    @State private var availableShortcuts: [String] = []
    @State private var loadedShortcuts: Bool = false

    private let timer = Timer.publish(every: 2.0, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 10) {
    // Header with Title + Master Toggle
            HStack(spacing: 6) {
                Image(systemName: "computermouse")
                    .font(.system(size: 12))
                    .foregroundColor(engine.config.enabled && hasAccessibility ? .accentColor : .secondary)
                Text("鼠标增强")
                    .font(.system(size: 12.5, weight: .semibold))
                Spacer()
                Toggle("", isOn: $engine.config.enabled)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .labelsHidden()
            }

            if !hasAccessibility {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundColor(.orange)
                    Text("需要「辅助功能」权限")
                        .font(.system(size: 10.5))
                        .foregroundColor(.orange)
                    Spacer()
                    Button("前往授权") {
                        onClosePopover()
                        engine.requestAccessibilityPermission()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.orange.opacity(0.18))
                    .foregroundColor(.orange)
                    .cornerRadius(5)
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.1)))
            }

            PanelSecondaryTabBar(
                items: [
                    PanelSecondaryTabItem(value: 0, title: "滚动"),
                    PanelSecondaryTabItem(value: 1, title: "按键映射"),
                    PanelSecondaryTabItem(value: 2, title: "指针")
                ],
                selection: $selectedTab
            )

            Group {
                if selectedTab == 0 {
                    scrollTab
                } else if selectedTab == 1 {
                    buttonsTab
                } else {
                    pointerTab
                }
            }
            .disabled(!engine.config.enabled)
            .opacity(engine.config.enabled ? 1.0 : 0.5)

            HStack {
                Button("恢复默认") {
                    engine.resetDefaults()
                }
                .buttonStyle(.panelHover(cornerRadius: 6, washInset: 3))
                .font(.system(size: 10.5))
                .foregroundColor(.secondary)

                Spacer()

                Text("仅作用于外接鼠标 · 实时生效")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 2)
        }
        .onChange(of: selectedTab) { _ in
            DispatchQueue.main.async { onSizeMayChange() }
        }
        .onChange(of: engine.config) { _ in
            DispatchQueue.main.async { onSizeMayChange() }
        }
        .onReceive(timer) { _ in
            hasAccessibility = engine.hasAccessibilityPermission
            if engine.config.enabled && hasAccessibility {
                engine.start()
            }
        }
    }

    // MARK: - Tabs

    private var scrollTab: some View {
        VStack(spacing: 8) {
            VStack(spacing: 7) {
                settingToggle("启用滚轮增强", isOn: $engine.config.scrollEnabled)
                settingToggle("反转滚轮方向（自然滚动）", isOn: $engine.config.reverseDirection)
                settingToggle("默认精细滚动", isOn: $engine.config.preciseScroll)

                HStack {
                    Text("平滑滚动")
                        .font(.system(size: 11))
                    Spacer()
                    Picker("", selection: $engine.config.smoothMode) {
                        ForEach(SmoothMode.allCases) { m in Text(m.label).tag(m) }
                    }
                    .pickerStyle(.segmented)
                    .controlSize(.mini)
                    .labelsHidden()
                    .frame(width: 155)
                }

                HStack {
                    Text("滚动速度")
                        .font(.system(size: 11))
                    Spacer()
                    Picker("", selection: $engine.config.speedPreset) {
                        ForEach(ScrollSpeedPreset.allCases) { p in Text(p.label).tag(p) }
                    }
                    .pickerStyle(.segmented)
                    .controlSize(.mini)
                    .labelsHidden()
                    .frame(width: 175)
                }

                if engine.config.speedPreset == .custom {
                    HStack(spacing: 6) {
                        Text("倍率")
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                        PanelCapsuleSlider(
                            value: $engine.config.customSpeed,
                            range: 0.4...3.0,
                            step: 0.1,
                            variant: .slim
                        )
                        Text(String(format: "%.1fx", engine.config.customSpeed))
                            .font(.system(size: 10.5, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .frame(width: 34, alignment: .trailing)
                    }
                }
            }
            .padding(10)
            .panelCardSurface(cornerRadius: PanelMetrics.cardCorner)

            VStack(spacing: 6) {
                HStack {
                    Text("修饰键 + 滚轮")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(.secondary)
                    Spacer()
                }
                modifierRow("横向滚动", selection: $engine.config.modHorizontal)
                modifierRow("精细滚动", selection: $engine.config.modPrecise)
                modifierRow("页面缩放", selection: $engine.config.modZoom)
                modifierRow("极速滚动", selection: $engine.config.modSwift)
            }
            .padding(10)
            .panelCardSurface(cornerRadius: PanelMetrics.cardCorner)
        }
    }

    private var buttonsTab: some View {
        VStack(spacing: 8) {
            VStack(spacing: 0) {
                settingToggle("启用按键重映射", isOn: $engine.config.buttonsEnabled)
            }
            .padding(10)
            .panelCardSurface(cornerRadius: PanelMetrics.cardCorner)

            buttonCard("中键（Button 3）", mapping: $engine.config.button3)
            buttonCard("侧键 4（后退键）", mapping: $engine.config.button4)
            buttonCard("侧键 5（前进键）", mapping: $engine.config.button5)
        }
        .onAppear {
            loadShortcutsIfNeeded()
        }
    }

    private var pointerTab: some View {
        VStack(spacing: 8) {
            VStack(spacing: 8) {
                settingToggle("使用 macOS 系统默认加速度", isOn: $engine.config.useSystemAcceleration)

                if !engine.config.useSystemAcceleration {
                    HStack(spacing: 6) {
                        Text("加速度")
                            .font(.system(size: 11))
                            .frame(width: 42, alignment: .leading)
                        PanelCapsuleSlider(
                            value: $engine.config.pointerAcceleration,
                            range: 0.0...2.5,
                            step: 0.05,
                            variant: .slim
                        )
                        Text(String(format: "%.2f", engine.config.pointerAcceleration))
                            .font(.system(size: 10.5, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .frame(width: 36, alignment: .trailing)
                    }
                    HStack(spacing: 6) {
                        Text("灵敏度")
                            .font(.system(size: 11))
                            .frame(width: 42, alignment: .leading)
                        PanelCapsuleSlider(
                            value: $engine.config.pointerSensitivity,
                            range: 0.4...2.0,
                            step: 0.05,
                            variant: .slim
                        )
                        Text(String(format: "%.2fx", engine.config.pointerSensitivity))
                            .font(.system(size: 10.5, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .frame(width: 36, alignment: .trailing)
                    }
                }
            }
            .padding(10)
            .panelCardSurface(cornerRadius: PanelMetrics.cardCorner)
        }
    }

    // MARK: - Helpers

    private func settingToggle(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 11))
            Spacer()
            Toggle("", isOn: isOn)
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
        }
    }

    private func modifierRow(_ title: String, selection: Binding<ScrollModifierKey>) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 11))
            Spacer()
            Picker("", selection: selection) {
                ForEach(ScrollModifierKey.allCases) { k in Text(k.label).tag(k) }
            }
            .pickerStyle(.menu)
            .controlSize(.small)
            .labelsHidden()
            .frame(width: 110)
        }
    }

    private func buttonCard(_ title: String, mapping: Binding<ButtonMapping>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundColor(.secondary)

            HStack {
                Text("单击")
                    .font(.system(size: 11))
                Spacer()
                Picker("", selection: mapping.clickAction) {
                    ForEach(MouseClickAction.builtInCases) { a in Text(a.label).tag(a) }
                    Divider()
                    ForEach(MouseClickAction.mediaCases) { a in Text(a.label).tag(a) }
                    Divider()
                    ForEach(MouseClickAction.extensibleCases) { a in Text(a.label).tag(a) }
                }
                .pickerStyle(.menu)
                .controlSize(.small)
                .labelsHidden()
                .frame(width: 185)
            }

            actionParameterRow(mapping: mapping)

            HStack {
                Text("按住 + 滚轮")
                    .font(.system(size: 11))
                Spacer()
                Picker("", selection: mapping.holdScrollAction) {
                    ForEach(MouseHoldScrollAction.allCases) { a in Text(a.label).tag(a) }
                }
                .pickerStyle(.menu)
                .controlSize(.small)
                .labelsHidden()
                .frame(width: 185)
            }
        }
        .padding(9)
        .panelCardSurface(cornerRadius: PanelMetrics.cardCorner)
    }

    @ViewBuilder
    private func actionParameterRow(mapping: Binding<ButtonMapping>) -> some View {
        switch mapping.wrappedValue.clickAction {
        case .customShortcut:
            HStack(spacing: 6) {
                Text("快捷键")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
                Spacer()
                ShortcutRecorderButton(combo: mapping.customShortcut)
                if mapping.wrappedValue.customShortcut != nil {
                    Button {
                        mapping.wrappedValue.customShortcut = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("清除快捷键")
                }
            }

        case .openApp:
            HStack(spacing: 6) {
                if let path = mapping.wrappedValue.appPath, !path.isEmpty {
                    let icon = NSWorkspace.shared.icon(forFile: path)
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 15, height: 15)
                    Text(FileManager.default.displayName(atPath: path))
                        .font(.system(size: 10.5))
                        .lineLimit(1)
                        .truncationMode(.middle)
                } else {
                    Text("未选择应用")
                        .font(.system(size: 10.5))
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button("选择应用…") {
                    chooseApplication(for: mapping)
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.5, weight: .medium))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.08)))
            }

        case .openURL:
            TextField("输入 URL 或 Scheme（如 raycast://…）", text: optionalTextBinding(mapping.urlString))
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .font(.system(size: 10.5))

        case .runShortcut:
            HStack(spacing: 5) {
                TextField("快捷指令名称", text: optionalTextBinding(mapping.shortcutName))
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .font(.system(size: 10.5))

                if !availableShortcuts.isEmpty {
                    Menu {
                        ForEach(availableShortcuts, id: \.self) { name in
                            Button(name) {
                                mapping.wrappedValue.shortcutName = name
                            }
                        }
                    } label: {
                        Image(systemName: "list.bullet")
                            .font(.system(size: 10.5))
                            .frame(width: 22, height: 20)
                            .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.08)))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("从本机快捷指令选择")
                }
            }

        case .runShell:
            TextField("Shell / osascript 命令", text: optionalTextBinding(mapping.shellCommand))
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .font(.system(size: 10.5, design: .monospaced))

        default:
            EmptyView()
        }
    }

    private func optionalTextBinding(_ binding: Binding<String?>) -> Binding<String> {
        Binding<String>(
            get: { binding.wrappedValue ?? "" },
            set: { binding.wrappedValue = $0 }
        )
    }

    private func chooseApplication(for mapping: Binding<ButtonMapping>) {
        GlassPopoverPanel.suppressDismiss = true
        let panel = NSOpenPanel()
        panel.title = "选择要打开或切换的应用"
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)

        let response = panel.runModal()
        if response == .OK, let url = panel.url {
            mapping.wrappedValue.appPath = url.path
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            GlassPopoverPanel.suppressDismiss = false
        }
    }

    private func loadShortcutsIfNeeded() {
        guard !loadedShortcuts else { return }
        loadedShortcuts = true
        DispatchQueue.global(qos: .utility).async {
            let proc = Process()
            let pipe = Pipe()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            proc.arguments = ["list"]
            proc.standardOutput = pipe
            proc.standardError = FileHandle.nullDevice
            do {
                try proc.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                proc.waitUntilExit()
                guard proc.terminationStatus == 0,
                      let out = String(data: data, encoding: .utf8) else { return }
                let names = out
                    .components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                DispatchQueue.main.async {
                    self.availableShortcuts = names
                }
            } catch {
                // Ignore if shortcuts CLI is unavailable
            }
        }
    }
}

private struct ShortcutRecorderButton: View {
    @Binding var combo: HotKeyCombo?
    @State private var isRecording = false
    @State private var monitor: Any?

    var body: some View {
        Button {
            if isRecording {
                stopRecording()
            } else {
                startRecording()
            }
        } label: {
            Text(labelText)
                .font(.system(size: 10.5, weight: .medium, design: combo != nil && !isRecording ? .monospaced : .default))
                .foregroundColor(isRecording ? .accentColor : (combo != nil ? .primary : .secondary))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(isRecording ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.08))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(isRecording ? Color.accentColor : Color.clear, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .onDisappear {
            stopRecording()
        }
    }

    private var labelText: String {
        if isRecording {
            return "按下快捷键… (Esc 取消)"
        }
        if let combo {
            return combo.displayLabel
        }
        return "点击录制…"
    }

    private func startRecording() {
        stopRecording()
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let mods = HotKeyCombo.carbonModifiers(from: event.modifierFlags)
            if Int(event.keyCode) == kVK_Escape && mods == 0 {
                stopRecording()
                return nil
            }
            combo = HotKeyCombo(keyCode: UInt32(event.keyCode), modifiers: mods)
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        isRecording = false
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}
