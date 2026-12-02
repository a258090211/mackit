import Cocoa
import SwiftUI

struct MouseSettingsInlineView: View {
    @ObservedObject var engine = MouseFixEngine.shared
    var onBack: () -> Void
    var onClosePopover: () -> Void
    var onSizeMayChange: () -> Void

    @State private var selectedTab: Int = 0
    @State private var hasAccessibility: Bool = MouseFixEngine.shared.hasAccessibilityPermission

    private let timer = Timer.publish(every: 2.0, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 10) {
            // Header with Back button + Master Toggle
            HStack(spacing: 6) {
                Button {
                    onBack()
                } label: {
                    HStack(spacing: 2) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .semibold))
                        Text("返回")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color.primary.opacity(0.07))
                    .cornerRadius(5)
                }
                .buttonStyle(.plain)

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

            Picker("", selection: $selectedTab) {
                Text("滚动").tag(0)
                Text("按键映射").tag(1)
                Text("指针").tag(2)
            }
            .pickerStyle(.segmented)
            .controlSize(.small)
            .labelsHidden()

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
                .buttonStyle(.plain)
                .font(.system(size: 10.5))
                .foregroundColor(.secondary)

                Spacer()

                Text("仅作用于外接鼠标 · 实时生效")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 2)
        }
        .padding(14)
        .frame(width: 316)
        .fixedSize(horizontal: false, vertical: true)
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
                        Slider(value: $engine.config.customSpeed, in: 0.4...3.0, step: 0.1)
                            .controlSize(.mini)
                        Text(String(format: "%.1fx", engine.config.customSpeed))
                            .font(.system(size: 10.5, design: .monospaced))
                            .frame(width: 34, alignment: .trailing)
                    }
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))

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
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
        }
    }

    private var buttonsTab: some View {
        VStack(spacing: 8) {
            VStack(spacing: 0) {
                settingToggle("启用按键重映射", isOn: $engine.config.buttonsEnabled)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))

            buttonCard("中键（Button 3）", mapping: $engine.config.button3)
            buttonCard("侧键 4（后退键）", mapping: $engine.config.button4)
            buttonCard("侧键 5（前进键）", mapping: $engine.config.button5)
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
                        Slider(value: $engine.config.pointerAcceleration, in: 0.0...2.5, step: 0.05)
                            .controlSize(.mini)
                        Text(String(format: "%.2f", engine.config.pointerAcceleration))
                            .font(.system(size: 10.5, design: .monospaced))
                            .frame(width: 36, alignment: .trailing)
                    }
                    HStack(spacing: 6) {
                        Text("灵敏度")
                            .font(.system(size: 11))
                            .frame(width: 42, alignment: .leading)
                        Slider(value: $engine.config.pointerSensitivity, in: 0.4...2.0, step: 0.05)
                            .controlSize(.mini)
                        Text(String(format: "%.2fx", engine.config.pointerSensitivity))
                            .font(.system(size: 10.5, design: .monospaced))
                            .frame(width: 36, alignment: .trailing)
                    }
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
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
                    ForEach(MouseClickAction.allCases) { a in Text(a.label).tag(a) }
                }
                .pickerStyle(.menu)
                .controlSize(.small)
                .labelsHidden()
                .frame(width: 175)
            }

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
                .frame(width: 175)
            }
        }
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color.primary.opacity(0.05)))
    }
}
