import Carbon
import Cocoa
import CoreGraphics
import Foundation
import IOKit.hidsystem

// MARK: - Key Combo Model (for custom mouse button shortcuts)

struct HotKeyCombo: Codable, Equatable, Hashable {
    var keyCode: UInt32
    var modifiers: UInt32 // Carbon modifier flags (cmdKey, optionKey, controlKey, shiftKey)

    var displayLabel: String {
        var s = ""
        if (modifiers & UInt32(controlKey)) != 0 { s += "⌃" }
        if (modifiers & UInt32(optionKey)) != 0 { s += "⌥" }
        if (modifiers & UInt32(shiftKey)) != 0 { s += "⇧" }
        if (modifiers & UInt32(cmdKey)) != 0 { s += "⌘" }
        s += Self.keyCodeName(keyCode)
        return s
    }

    static func keyCodeName(_ code: UInt32) -> String {
        switch Int(code) {
        case kVK_Space: return "Space"
        case kVK_Return: return "↩"
        case kVK_Tab: return "⇥"
        case kVK_Escape: return "Esc"
        case kVK_ANSI_A: return "A"
        case kVK_ANSI_B: return "B"
        case kVK_ANSI_C: return "C"
        case kVK_ANSI_D: return "D"
        case kVK_ANSI_E: return "E"
        case kVK_ANSI_F: return "F"
        case kVK_ANSI_G: return "G"
        case kVK_ANSI_H: return "H"
        case kVK_ANSI_I: return "I"
        case kVK_ANSI_J: return "J"
        case kVK_ANSI_K: return "K"
        case kVK_ANSI_L: return "L"
        case kVK_ANSI_M: return "M"
        case kVK_ANSI_N: return "N"
        case kVK_ANSI_O: return "O"
        case kVK_ANSI_P: return "P"
        case kVK_ANSI_Q: return "Q"
        case kVK_ANSI_R: return "R"
        case kVK_ANSI_S: return "S"
        case kVK_ANSI_T: return "T"
        case kVK_ANSI_U: return "U"
        case kVK_ANSI_V: return "V"
        case kVK_ANSI_W: return "W"
        case kVK_ANSI_X: return "X"
        case kVK_ANSI_Y: return "Y"
        case kVK_ANSI_Z: return "Z"
        case kVK_ANSI_0: return "0"
        case kVK_ANSI_1: return "1"
        case kVK_ANSI_2: return "2"
        case kVK_ANSI_3: return "3"
        case kVK_ANSI_4: return "4"
        case kVK_ANSI_5: return "5"
        case kVK_ANSI_6: return "6"
        case kVK_ANSI_7: return "7"
        case kVK_ANSI_8: return "8"
        case kVK_ANSI_9: return "9"
        case kVK_ANSI_Minus: return "-"
        case kVK_ANSI_Equal: return "="
        case kVK_ANSI_LeftBracket: return "["
        case kVK_ANSI_RightBracket: return "]"
        case kVK_ANSI_Backslash: return "\\"
        case kVK_ANSI_Semicolon: return ";"
        case kVK_ANSI_Quote: return "'"
        case kVK_ANSI_Comma: return ","
        case kVK_ANSI_Period: return "."
        case kVK_ANSI_Slash: return "/"
        case kVK_ANSI_Grave: return "`"
        case kVK_Delete: return "⌫"
        case kVK_ForwardDelete: return "⌦"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        case kVK_Home: return "Home"
        case kVK_End: return "End"
        case kVK_PageUp: return "PgUp"
        case kVK_PageDown: return "PgDn"
        case kVK_F1: return "F1"
        case kVK_F2: return "F2"
        case kVK_F3: return "F3"
        case kVK_F4: return "F4"
        case kVK_F5: return "F5"
        case kVK_F6: return "F6"
        case kVK_F7: return "F7"
        case kVK_F8: return "F8"
        case kVK_F9: return "F9"
        case kVK_F10: return "F10"
        case kVK_F11: return "F11"
        case kVK_F12: return "F12"
        default: return "Key(\(code))"
        }
    }

    var cgEventFlags: CGEventFlags {
        var f: CGEventFlags = []
        if (modifiers & UInt32(cmdKey)) != 0 { f.insert(.maskCommand) }
        if (modifiers & UInt32(optionKey)) != 0 { f.insert(.maskAlternate) }
        if (modifiers & UInt32(controlKey)) != 0 { f.insert(.maskControl) }
        if (modifiers & UInt32(shiftKey)) != 0 { f.insert(.maskShift) }
        return f
    }

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if flags.contains(.command) { m |= UInt32(cmdKey) }
        if flags.contains(.option) { m |= UInt32(optionKey) }
        if flags.contains(.control) { m |= UInt32(controlKey) }
        if flags.contains(.shift) { m |= UInt32(shiftKey) }
        return m
    }
}

// MARK: - Independent Mouse Configuration Models (Full Mac Mouse Fix parity)

enum SmoothMode: String, Codable, CaseIterable, Identifiable {
    case off = "off"
    case regular = "regular"
    case high = "high"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .off: return "关闭"
        case .regular: return "标准"
        case .high: return "高平滑"
        }
    }
}

enum ScrollSpeedPreset: String, Codable, CaseIterable, Identifiable {
    case slow = "slow"
    case system = "system"
    case fast = "fast"
    case custom = "custom"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .slow: return "慢"
        case .system: return "系统"
        case .fast: return "快"
        case .custom: return "自定义"
        }
    }
}

enum ScrollModifierKey: String, Codable, CaseIterable, Identifiable {
    case none = "none"
    case shift = "shift"
    case control = "control"
    case option = "option"
    case command = "command"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .none: return "无"
        case .shift: return "⇧ Shift"
        case .control: return "⌃ Control"
        case .option: return "⌥ Option"
        case .command: return "⌘ Command"
        }
    }

    func matches(_ flags: CGEventFlags) -> Bool {
        switch self {
        case .none: return false
        case .shift: return flags.contains(.maskShift)
        case .control: return flags.contains(.maskControl)
        case .option: return flags.contains(.maskAlternate)
        case .command: return flags.contains(.maskCommand)
        }
    }
}

enum MouseClickAction: String, Codable, CaseIterable, Identifiable {
    case none = "none"
    case missionControl = "missionControl"
    case showDesktop = "showDesktop"
    case appExpose = "appExpose"
    case launchpad = "launchpad"
    case back = "back"
    case forward = "forward"
    case spaceLeft = "spaceLeft"
    case spaceRight = "spaceRight"
    case playPause = "playPause"
    case nextTrack = "nextTrack"
    case previousTrack = "previousTrack"
    case mute = "mute"
    case customShortcut = "customShortcut"
    case openApp = "openApp"
    case openURL = "openURL"
    case runShortcut = "runShortcut"
    case runShell = "runShell"

    static var builtInCases: [MouseClickAction] {
        [.none, .missionControl, .showDesktop, .appExpose, .launchpad, .back, .forward, .spaceLeft, .spaceRight]
    }

    static var mediaCases: [MouseClickAction] {
        [.playPause, .nextTrack, .previousTrack, .mute]
    }

    static var extensibleCases: [MouseClickAction] {
        [.customShortcut, .openApp, .openURL, .runShortcut, .runShell]
    }

    var id: String { rawValue }
    var label: String {
        switch self {
        case .none: return "默认（不拦截）"
        case .missionControl: return "调度中心 (Mission Control)"
        case .showDesktop: return "显示桌面"
        case .appExpose: return "应用窗口 (App Exposé)"
        case .launchpad: return "微启动台"
        case .back: return "后退 (⌘[)"
        case .forward: return "前进 (⌘])"
        case .spaceLeft: return "左侧桌面 (⌃←)"
        case .spaceRight: return "右侧桌面 (⌃→)"
        case .playPause: return "播放 / 暂停"
        case .nextTrack: return "下一曲"
        case .previousTrack: return "上一曲"
        case .mute: return "静音切换"
        case .customShortcut: return "自定义快捷键…"
        case .openApp: return "打开 / 切换应用…"
        case .openURL: return "打开 URL / Scheme…"
        case .runShortcut: return "运行快捷指令…"
        case .runShell: return "运行 Shell / AppleScript…"
        }
    }
}

enum MouseHoldScrollAction: String, Codable, CaseIterable, Identifiable {
    case none = "none"
    case switchSpaces = "switchSpaces"
    case switchBetterStageTabs = "switchBetterStageTabs"
    case zoom = "zoom"
    case horizontalScroll = "horizontalScroll"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .none: return "无"
        case .switchSpaces: return "左右切换桌面空间"
        case .switchBetterStageTabs: return "BetterStage 切换标签页"
        case .zoom: return "缩放 (⌘+/⌘-)"
        case .horizontalScroll: return "横向滚动"
        }
    }
}

struct ButtonMapping: Codable, Equatable {
    var clickAction: MouseClickAction
    var holdScrollAction: MouseHoldScrollAction

    var customShortcut: HotKeyCombo? = nil
    var appPath: String? = nil
    var urlString: String? = nil
    var shortcutName: String? = nil
    var shellCommand: String? = nil
}

struct MouseFixConfig: Codable, Equatable {
    // Master
    var enabled: Bool = true

    // Scroll
    var scrollEnabled: Bool = true
    var reverseDirection: Bool = true
    var smoothMode: SmoothMode = .regular
    var speedPreset: ScrollSpeedPreset = .system
    var customSpeed: Double = 1.0
    var preciseScroll: Bool = false

    // Scroll Modifiers
    var modHorizontal: ScrollModifierKey = .shift
    var modPrecise: ScrollModifierKey = .option
    var modZoom: ScrollModifierKey = .command
    var modSwift: ScrollModifierKey = .none

    // Pointer
    var useSystemAcceleration: Bool = true
    var pointerAcceleration: Double = 0.6875
    var pointerSensitivity: Double = 1.0

    // Buttons (Button 3 = Middle, Button 4 = Back, Button 5 = Forward)
    var buttonsEnabled: Bool = true
    var button3: ButtonMapping = ButtonMapping(clickAction: .none, holdScrollAction: .none)
    var button4: ButtonMapping = ButtonMapping(clickAction: .none, holdScrollAction: .none)
    var button5: ButtonMapping = ButtonMapping(clickAction: .missionControl, holdScrollAction: .switchSpaces)
}

// MARK: - MouseFix Engine

final class MouseFixEngine: ObservableObject {
    static let shared = MouseFixEngine()

    private let storageKey = "MacKit.MouseFixConfig.v1"
    private let syntheticTag: Int64 = 0x4D4B_4954 // "MKIT"

    @Published var config: MouseFixConfig {
        didSet {
            saveConfig()
            applyConfig()
        }
    }

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    // Smooth scroll state
    private var smoothTimer: DispatchSourceTimer?
    private var pendingY: Double = 0
    private var pendingX: Double = 0

    // Active held mouse buttons (CG button number: 2=middle/btn3, 3=btn4, 4=btn5)
    private var heldButtonNumber: Int64? = nil
    private var heldButtonDidScroll: Bool = false
    private var lastSpaceSwitchTime: TimeInterval = 0
    private var lastZoomTime: TimeInterval = 0
    private var lastTabSwitchTime: TimeInterval = 0
    private var tabSwitchAccumulator: Double = 0
    private var cachedBetterStageTabKeys: (prev: (CGKeyCode, CGEventFlags), next: (CGKeyCode, CGEventFlags), fetchedAt: TimeInterval)? = nil

    private init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(MouseFixConfig.self, from: data) {
            self.config = decoded
        } else {
            self.config = MouseFixConfig()
        }
    }

    private func saveConfig() {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    func resetDefaults() {
        config = MouseFixConfig()
    }

    func applyConfig() {
        if config.enabled {
            start()
        } else {
            stop()
        }
        applyPointerAcceleration()
    }

    var hasAccessibilityPermission: Bool {
        AXIsProcessTrusted()
    }

    func requestAccessibilityPermission() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func applyPointerAcceleration() {
        guard config.enabled, !config.useSystemAcceleration else { return }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }
        var connect: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &connect) == KERN_SUCCESS else {
            return
        }
        defer { IOServiceClose(connect) }
        let accel = max(0.0, min(3.0, config.pointerAcceleration * config.pointerSensitivity))
        _ = IOHIDSetAccelerationWithKey(connect, kIOHIDMouseAccelerationType as CFString, accel)
    }

    func start() {
        guard config.enabled else { return }
        guard eventTap == nil else { return }
        guard AXIsProcessTrusted() else { return }

        let mask: CGEventMask =
            (1 << CGEventType.scrollWheel.rawValue) |
            (1 << CGEventType.otherMouseDown.rawValue) |
            (1 << CGEventType.otherMouseUp.rawValue)

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon -> Unmanaged<CGEvent>? in
                guard let refcon = refcon else { return Unmanaged.passUnretained(event) }
                let engine = Unmanaged<MouseFixEngine>.fromOpaque(refcon).takeUnretainedValue()
                return engine.handleEvent(type: type, event: event)
            },
            userInfo: selfPtr
        ) else {
            return
        }

        eventTap = tap
        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        runLoopSource = src
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        LogitechButtonDiverter.shared.start()
        applyPointerAcceleration()
    }

    func stop() {
        stopSmoothTimer()
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let src = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes)
        }
        runLoopSource = nil
        eventTap = nil
        pendingX = 0
        pendingY = 0
        heldButtonNumber = nil
        heldButtonDidScroll = false
        DockSwipeSimulator.shared.endGesture()
    }

    private func mapping(for cgButtonNumber: Int64) -> ButtonMapping? {
        switch cgButtonNumber {
        case 2: return config.button3 // Middle button
        case 3: return config.button4 // Side button 4
        case 4: return config.button5 // Side button 5
        default: return nil
        }
    }

    private func handleEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        if event.getIntegerValueField(.eventSourceUserData) == syntheticTag {
            return Unmanaged.passUnretained(event)
        }

        switch type {
        case .otherMouseDown:
            guard config.buttonsEnabled else { return Unmanaged.passUnretained(event) }
            let btn = event.getIntegerValueField(.mouseEventButtonNumber)
            if let map = mapping(for: btn), (map.clickAction != .none || map.holdScrollAction != .none) {
                heldButtonNumber = btn
                heldButtonDidScroll = false
                tabSwitchAccumulator = 0
                return nil
            }
            return Unmanaged.passUnretained(event)

        case .otherMouseUp:
            guard config.buttonsEnabled else { return Unmanaged.passUnretained(event) }
            let btn = event.getIntegerValueField(.mouseEventButtonNumber)
            if heldButtonNumber == btn, let map = mapping(for: btn) {
                let didScroll = heldButtonDidScroll
                let loc = event.location
                heldButtonNumber = nil
                heldButtonDidScroll = false
                tabSwitchAccumulator = 0
                if DockSwipeSimulator.shared.active {
                    DockSwipeSimulator.shared.endGesture()
                }
                if !didScroll {
                    if map.clickAction != .none {
                        performClickAction(map)
                    } else {
                        // clickAction is .none ("默认（不拦截）"), re-post the original button click
                        repostOtherMouseClick(buttonNumber: btn, location: loc)
                    }
                }
                return nil
            }
            return Unmanaged.passUnretained(event)

        case .scrollWheel:
            let isContinuous = event.getIntegerValueField(.scrollWheelEventIsContinuous)
            let momentumPhase = event.getIntegerValueField(.scrollWheelEventMomentumPhase)

            var dy = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
            if dy == 0 {
                dy = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
            }
            if dy == 0 {
                dy = Double(event.getIntegerValueField(.scrollWheelEventDeltaAxis1)) * 10.0
            }
            var dx = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2)

            // 1. Check held button + scroll mapping first (supports both discrete & high-res/continuous mice)
            if config.buttonsEnabled, let held = heldButtonNumber, let map = mapping(for: held), map.holdScrollAction != .none {
                if momentumPhase != 0 {
                    return nil
                }
                heldButtonDidScroll = true
                let dir = config.reverseDirection ? -dy : dy
                switch map.holdScrollAction {
                case .switchSpaces:
                    if abs(dy) > 0.05 {
                        // Native DockSwipe gesture (tracks scroll wheel fluidly & supports instant mid-swipe reversal)
                        DockSwipeSimulator.shared.feedScroll(delta: dir)
                    }
                    return nil
                case .switchBetterStageTabs:
                    let now = ProcessInfo.processInfo.systemUptime
                    if isContinuous == 0 {
                        // Discrete notched wheel: 1 notch = 1 tab switch, ignore rapid bounce within cooldown
                        if now - lastTabSwitchTime >= 0.18 && abs(dy) > 0.05 {
                            lastTabSwitchTime = now
                            triggerBetterStageTabSwitch(next: dir < 0)
                        }
                    } else {
                        // Continuous / high-res wheel: ignore tail events during cooldown to prevent double-jumps
                        guard now - lastTabSwitchTime >= 0.22 else { return nil }
                        if (tabSwitchAccumulator > 0 && dir < 0) || (tabSwitchAccumulator < 0 && dir > 0) {
                            tabSwitchAccumulator = 0
                        }
                        tabSwitchAccumulator += dir
                        if abs(tabSwitchAccumulator) >= 45.0 {
                            let goNext = tabSwitchAccumulator < 0
                            tabSwitchAccumulator = 0
                            lastTabSwitchTime = now
                            triggerBetterStageTabSwitch(next: goNext)
                        }
                    }
                    return nil
                case .zoom:
                    let now = ProcessInfo.processInfo.systemUptime
                    if now - lastZoomTime >= 0.08 && abs(dy) > 0.1 {
                        lastZoomTime = now
                        triggerKey(keyCode: dir > 0 ? 24 : 27, flags: .maskCommand) // Cmd+= / Cmd+-
                    }
                    return nil
                case .horizontalScroll:
                    let hDelta = dir * effectiveSpeedMultiplier()
                    if config.smoothMode != .off {
                        pendingX += hDelta * 3.6
                        ensureSmoothTimer()
                        return nil
                    } else {
                        event.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: 0)
                        event.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: hDelta)
                        return Unmanaged.passUnretained(event)
                    }
                case .none:
                    break
                }
            }

            // Only intercept discrete external mouse wheels; leave trackpad untouched!
            if isContinuous != 0 {
                return Unmanaged.passUnretained(event)
            }

            guard config.scrollEnabled else { return Unmanaged.passUnretained(event) }

            let flags = event.flags

            // Zoom modifier
            if config.modZoom.matches(flags) {
                if config.reverseDirection {
                    event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: -event.getIntegerValueField(.scrollWheelEventDeltaAxis1))
                    event.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: -dy)
                }
                return Unmanaged.passUnretained(event)
            }

            if config.reverseDirection {
                dy = -dy
                dx = -dx
            }

            var mult = effectiveSpeedMultiplier()
            if config.preciseScroll || config.modPrecise.matches(flags) {
                mult *= 0.35
            } else if config.modSwift.matches(flags) {
                mult *= 2.4
            }

            dy *= mult
            dx *= mult

            // Horizontal modifier
            if config.modHorizontal.matches(flags) {
                dx = dy
                dy = 0
            }

            if config.smoothMode != .off {
                let scale = config.smoothMode == .high ? 4.4 : 3.6
                pendingY += dy * scale
                pendingX += dx * scale
                ensureSmoothTimer()
                return nil
            } else {
                event.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: dy)
                event.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: dx)
                return Unmanaged.passUnretained(event)
            }

        default:
            return Unmanaged.passUnretained(event)
        }
    }

    private func effectiveSpeedMultiplier() -> Double {
        switch config.speedPreset {
        case .slow: return 0.65
        case .system: return 1.0
        case .fast: return 1.65
        case .custom: return max(0.3, min(3.5, config.customSpeed))
        }
    }

    private func ensureSmoothTimer() {
        guard smoothTimer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now(), repeating: .milliseconds(8)) // ~120Hz
        timer.setEventHandler { [weak self] in
            self?.tickSmoothScroll()
        }
        smoothTimer = timer
        timer.resume()
    }

    private func stopSmoothTimer() {
        smoothTimer?.cancel()
        smoothTimer = nil
    }

    private func tickSmoothScroll() {
        if abs(pendingY) < 0.3 && abs(pendingX) < 0.3 {
            pendingY = 0
            pendingX = 0
            stopSmoothTimer()
            return
        }

        let factor = config.smoothMode == .high ? 0.15 : 0.22
        let stepY = pendingY * factor
        let stepX = pendingX * factor
        pendingY -= stepY
        pendingX -= stepX

        if let ev = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .pixel,
            wheelCount: 2,
            wheel1: Int32(stepY.rounded()),
            wheel2: Int32(stepX.rounded()),
            wheel3: 0
        ) {
            ev.setIntegerValueField(.eventSourceUserData, value: syntheticTag)
            ev.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: stepY)
            ev.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: stepX)
            ev.post(tap: .cghidEventTap)
        }
    }

    private func performClickAction(_ mapping: ButtonMapping) {
        switch mapping.clickAction {
        case .none:
            break
        case .missionControl:
            DispatchQueue.main.async {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Mission Control.app"))
            }
        case .showDesktop:
            postSymbolicHotKey(36, fallbackKeyCode: 103, fallbackFlags: .maskSecondaryFn) // Show Desktop
        case .appExpose:
            postSymbolicHotKey(33, fallbackKeyCode: 125, fallbackFlags: [.maskControl, .maskSecondaryFn]) // App Exposé
        case .launchpad:
            DispatchQueue.main.async {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Launchpad.app"))
            }
        case .back:
            triggerKey(keyCode: 33, flags: .maskCommand) // Cmd+[
        case .forward:
            triggerKey(keyCode: 30, flags: .maskCommand) // Cmd+]
        case .spaceLeft:
            postSymbolicHotKey(79, fallbackKeyCode: 123, fallbackFlags: [.maskControl, .maskSecondaryFn]) // Space Left
        case .spaceRight:
            postSymbolicHotKey(81, fallbackKeyCode: 124, fallbackFlags: [.maskControl, .maskSecondaryFn]) // Space Right
        case .playPause:
            postMediaKey(16) // NX_KEYTYPE_PLAY
        case .nextTrack:
            postMediaKey(17) // NX_KEYTYPE_NEXT
        case .previousTrack:
            postMediaKey(18) // NX_KEYTYPE_PREVIOUS
        case .mute:
            postMediaKey(7) // NX_KEYTYPE_MUTE
        case .customShortcut:
            if let combo = mapping.customShortcut {
                triggerKey(keyCode: CGKeyCode(combo.keyCode), flags: combo.cgEventFlags)
            }
        case .openApp:
            guard let rawPath = mapping.appPath?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !rawPath.isEmpty else { return }
            let appURL = URL(fileURLWithPath: rawPath).standardizedFileURL
            DispatchQueue.main.async {
                if let front = NSWorkspace.shared.frontmostApplication,
                   front.bundleURL?.standardizedFileURL.path == appURL.path {
                    front.hide()
                } else {
                    let config = NSWorkspace.OpenConfiguration()
                    config.activates = true
                    NSWorkspace.shared.openApplication(at: appURL, configuration: config, completionHandler: nil)
                }
            }
        case .openURL:
            guard let rawURL = mapping.urlString?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !rawURL.isEmpty,
                  let url = URL(string: rawURL) else { return }
            DispatchQueue.main.async {
                NSWorkspace.shared.open(url)
            }
        case .runShortcut:
            guard let name = mapping.shortcutName?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
                proc.arguments = ["run", name]
                proc.standardOutput = FileHandle.nullDevice
                proc.standardError = FileHandle.nullDevice
                try? proc.run()
            }
        case .runShell:
            guard let cmd = mapping.shellCommand?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !cmd.isEmpty else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/bin/zsh")
                proc.arguments = ["-lc", cmd]
                proc.standardOutput = FileHandle.nullDevice
                proc.standardError = FileHandle.nullDevice
                try? proc.run()
            }
        }
    }

    private func postMediaKey(_ keyType: Int32) {
        DispatchQueue.main.async {
            for isDown in [true, false] {
                let flags = NSEvent.ModifierFlags(rawValue: isDown ? 0xa00 : 0xb00)
                let data1 = (Int(keyType) << 16) | ((isDown ? 0xa : 0xb) << 8)
                if let ev = NSEvent.otherEvent(
                    with: .systemDefined,
                    location: .zero,
                    modifierFlags: flags,
                    timestamp: 0,
                    windowNumber: 0,
                    context: nil,
                    subtype: 8,
                    data1: data1,
                    data2: -1
                )?.cgEvent {
                    ev.post(tap: .cghidEventTap)
                }
            }
        }
    }

    private func repostOtherMouseClick(buttonNumber: Int64, location: CGPoint) {
        DispatchQueue.main.async {
            guard let cgBtn = CGMouseButton(rawValue: UInt32(buttonNumber)),
                  let down = CGEvent(mouseEventSource: nil, mouseType: .otherMouseDown, mouseCursorPosition: location, mouseButton: cgBtn),
                  let up = CGEvent(mouseEventSource: nil, mouseType: .otherMouseUp, mouseCursorPosition: location, mouseButton: cgBtn) else {
                return
            }
            down.setIntegerValueField(.mouseEventButtonNumber, value: buttonNumber)
            up.setIntegerValueField(.mouseEventButtonNumber, value: buttonNumber)
            down.setIntegerValueField(.eventSourceUserData, value: self.syntheticTag)
            up.setIntegerValueField(.eventSourceUserData, value: self.syntheticTag)
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
        }
    }

    // Dynamic SkyLight/CoreGraphics SymbolicHotKey lookup (same mechanism as Mac Mouse Fix SymbolicHotKeys.m)
    private typealias CGSIsSymbolicHotKeyEnabledFn = @convention(c) (Int32) -> Bool
    private typealias CGSSetSymbolicHotKeyEnabledFn = @convention(c) (Int32, Bool) -> CGError
    private typealias CGSGetSymbolicHotKeyValueFn = @convention(c) (Int32, UnsafeMutablePointer<UInt16>, UnsafeMutablePointer<UInt16>, UnsafeMutablePointer<UInt32>) -> CGError
    private typealias CGSSetSymbolicHotKeyValueFn = @convention(c) (Int32, UInt16, UInt16, UInt32) -> CGError

    private func postSymbolicHotKey(_ shk: Int32, fallbackKeyCode: CGKeyCode, fallbackFlags: CGEventFlags) {
        DispatchQueue.main.async {
            let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
            let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
            func loadSym<T>(_ name: String, as type: T.Type) -> T? {
                if let p = dlsym(rtldDefault, name) {
                    return unsafeBitCast(p, to: type)
                }
                if let h = skyLight, let p = dlsym(h, name) {
                    return unsafeBitCast(p, to: type)
                }
                return nil
            }

            if let isEnabledFn = loadSym("CGSIsSymbolicHotKeyEnabled", as: CGSIsSymbolicHotKeyEnabledFn.self),
               let getValFn = loadSym("CGSGetSymbolicHotKeyValue", as: CGSGetSymbolicHotKeyValueFn.self) {
                var keq: UInt16 = 0
                var vkc: UInt16 = 0
                var mods: UInt32 = 0
                _ = getValFn(shk, &keq, &vkc, &mods)

                if isEnabledFn(shk) && vkc != 65535 {
                    self.postSessionKey(keyCode: CGKeyCode(vkc), flags: CGEventFlags(rawValue: UInt64(mods)))
                    return
                } else if let setEnabledFn = loadSym("CGSSetSymbolicHotKeyEnabled", as: CGSSetSymbolicHotKeyEnabledFn.self),
                          let setValFn = loadSym("CGSSetSymbolicHotKeyValue", as: CGSSetSymbolicHotKeyValueFn.self) {
                    _ = setEnabledFn(shk, true)
                    let outOfReachVkc: UInt16 = UInt16(400 + shk)
                    let fnNumpadMods: UInt32 = 0x00A0_0000 // kCGSNumericPadKeyMask | kCGSFunctionKeyMask
                    _ = setValFn(shk, 65535, outOfReachVkc, fnNumpadMods)
                    self.postSessionKey(keyCode: CGKeyCode(outOfReachVkc), flags: CGEventFlags(rawValue: UInt64(fnNumpadMods)))
                    return
                }
            }

            self.postSessionKey(keyCode: fallbackKeyCode, flags: fallbackFlags)
        }
    }

    private func postSessionKey(keyCode: CGKeyCode, flags: CGEventFlags) {
        // Matches Mac Mouse Fix SymbolicHotKeys.m: post to kCGSessionEventTap with source = NULL,
        // and restore original modifier flags on keyUp.
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: false) else { return }
        let originalFlags = down.flags
        down.flags = flags
        up.flags = originalFlags
        down.post(tap: .cgSessionEventTap)
        up.post(tap: .cgSessionEventTap)
    }

    private func triggerKey(keyCode: CGKeyCode, flags: CGEventFlags) {
        DispatchQueue.main.async {
            self.postSessionKey(keyCode: keyCode, flags: flags)
        }
    }

    // MARK: - BetterStageReplica Tab Switching

    private func triggerBetterStageTabSwitch(next: Bool) {
        let keys = resolveBetterStageTabKeys()
        let chosen = next ? keys.next : keys.prev
        triggerKey(keyCode: chosen.0, flags: chosen.1)
    }

    /// Reads BetterStageReplica's tab-switching shortcuts (`tab--1` / `tab-1`) from its preferences,
    /// falling back to its default Standard preset (`⌃⌥[` / `⌃⌥]`).
    private func resolveBetterStageTabKeys() -> (prev: (CGKeyCode, CGEventFlags), next: (CGKeyCode, CGEventFlags)) {
        let now = ProcessInfo.processInfo.systemUptime
        if let cached = cachedBetterStageTabKeys, now - cached.fetchedAt < 2.0 {
            return (cached.prev, cached.next)
        }

        let defaultFlags: CGEventFlags = [.maskControl, .maskAlternate]
        var prevKey: (CGKeyCode, CGEventFlags) = (33, defaultFlags) // ⌃⌥[
        var nextKey: (CGKeyCode, CGEventFlags) = (30, defaultFlags) // ⌃⌥]

        if let suite = UserDefaults(suiteName: "local.betterstage.replica"),
           let data = suite.data(forKey: "productOptions"),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let bindings = root["bindings"] as? [String: Any] {
                if let prev = parseBetterStageBinding(bindings["tab--1"]) {
                    prevKey = prev
                }
                if let next = parseBetterStageBinding(bindings["tab-1"]) {
                    nextKey = next
                }
            }
        }

        cachedBetterStageTabKeys = (prev: prevKey, next: nextKey, fetchedAt: now)
        return (prevKey, nextKey)
    }

    private func parseBetterStageBinding(_ raw: Any?) -> (CGKeyCode, CGEventFlags)? {
        guard let dict = raw as? [String: Any],
              let keyDict = dict["key"] as? [String: Any],
              let codeNum = keyDict["code"] as? NSNumber,
              let flagsNum = keyDict["flags"] as? NSNumber else {
            return nil
        }
        let keyCode = CGKeyCode(codeNum.uint16Value)
        let rawFlags = flagsNum.uint64Value
        let cgFlags = betterStageFlagsToCGEventFlags(rawFlags)
        return (keyCode, cgFlags)
    }

    private func betterStageFlagsToCGEventFlags(_ raw: UInt64) -> CGEventFlags {
        var flags: CGEventFlags = []
        // Support both NSEvent/CGEvent modifier bits (0x20000...0x100000) and Carbon bits (0x100...0x1000)
        if (raw & 0x001E_0000) != 0 {
            if (raw & UInt64(CGEventFlags.maskCommand.rawValue)) != 0 { flags.insert(.maskCommand) }
            if (raw & UInt64(CGEventFlags.maskShift.rawValue)) != 0 { flags.insert(.maskShift) }
            if (raw & UInt64(CGEventFlags.maskAlternate.rawValue)) != 0 { flags.insert(.maskAlternate) }
            if (raw & UInt64(CGEventFlags.maskControl.rawValue)) != 0 { flags.insert(.maskControl) }
        } else {
            if (raw & 0x0100) != 0 { flags.insert(.maskCommand) }   // cmdKey
            if (raw & 0x0200) != 0 { flags.insert(.maskShift) }     // shiftKey
            if (raw & 0x0800) != 0 { flags.insert(.maskAlternate) } // optionKey
            if (raw & 0x1000) != 0 { flags.insert(.maskControl) }   // controlKey
        }
        return flags
    }
}
