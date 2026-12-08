import Carbon
import Cocoa
import Foundation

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

    static let optSpace = HotKeyCombo(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey))
    static let ctrlOptSpace = HotKeyCombo(keyCode: UInt32(kVK_Space), modifiers: UInt32(controlKey | optionKey))
    static let ctrlOptL = HotKeyCombo(keyCode: UInt32(kVK_ANSI_L), modifiers: UInt32(controlKey | optionKey))
    static let ctrlOptC = HotKeyCombo(keyCode: UInt32(kVK_ANSI_C), modifiers: UInt32(controlKey | optionKey))
    static let ctrlOptK = HotKeyCombo(keyCode: UInt32(kVK_ANSI_K), modifiers: UInt32(controlKey | optionKey))
    static let ctrlOptD = HotKeyCombo(keyCode: UInt32(kVK_ANSI_D), modifiers: UInt32(controlKey | optionKey))
}

enum GlobalHotKeyAction: String, CaseIterable, Codable, Identifiable {
    case toggleMiniLaunchpad
    case toggleCalendar
    case toggleCaffeinate
    case startCleanMode

    var id: String { rawValue }

    var title: String {
        switch self {
        case .toggleMiniLaunchpad: return "微启动台"
        case .toggleCalendar: return "切换日历"
        case .toggleCaffeinate: return "切换防休眠"
        case .startCleanMode: return "屏幕清洁"
        }
    }

    var defaultCombo: HotKeyCombo {
        switch self {
        case .toggleMiniLaunchpad: return .optSpace
        case .toggleCalendar: return .ctrlOptD
        case .toggleCaffeinate: return .ctrlOptC
        case .startCleanMode: return .ctrlOptK
        }
    }

    var presetCombos: [HotKeyCombo] {
        switch self {
        case .toggleMiniLaunchpad: return [.optSpace, .ctrlOptSpace, .ctrlOptL]
        case .toggleCalendar: return [.ctrlOptD, HotKeyCombo(keyCode: UInt32(kVK_ANSI_C), modifiers: UInt32(controlKey | shiftKey))]
        case .toggleCaffeinate: return [.ctrlOptC, HotKeyCombo(keyCode: UInt32(kVK_ANSI_S), modifiers: UInt32(controlKey | optionKey))]
        case .startCleanMode: return [.ctrlOptK, HotKeyCombo(keyCode: UInt32(kVK_ANSI_X), modifiers: UInt32(controlKey | optionKey))]
        }
    }
}

struct GlobalHotKeyConfig: Codable, Equatable {
    struct BindingConfig: Codable, Equatable {
        var enabled: Bool
        var combo: HotKeyCombo
    }

    var bindings: [String: BindingConfig] = [:]

    func binding(for action: GlobalHotKeyAction) -> BindingConfig {
        bindings[action.rawValue] ?? BindingConfig(enabled: false, combo: action.defaultCombo)
    }

    mutating func setBinding(_ binding: BindingConfig, for action: GlobalHotKeyAction) {
        bindings[action.rawValue] = binding
    }
}

/// Zero-Accessibility global hotkeys powered by Carbon RegisterEventHotKey.
final class GlobalHotKeyManager: ObservableObject {
    static let shared = GlobalHotKeyManager()

    private let storageKey = "MacKit.GlobalHotKeys.v1"
    private static let signature: OSType = 0x4D4B_484B // 'MKHK'

    private struct Registration {
        let hotKeyID: UInt32
        let ref: EventHotKeyRef
        let action: GlobalHotKeyAction
    }

    @Published var config: GlobalHotKeyConfig {
        didSet {
            saveConfig()
            reapplyAll()
        }
    }

    @Published private(set) var conflicts: [GlobalHotKeyAction: String] = [:]

    var onTrigger: ((GlobalHotKeyAction) -> Void)?

    private var eventHandlerRef: EventHandlerRef?
    private var registrations: [UInt32: Registration] = [:]
    private var pressedHotKeyIDs: Set<UInt32> = []
    private var nextHotKeyID: UInt32 = 1

    private static let handlerUPP: EventHandlerUPP = { _, event, userData in
        guard let event, let userData else {
            return OSStatus(eventNotHandledErr)
        }
        let manager = Unmanaged<GlobalHotKeyManager>.fromOpaque(userData).takeUnretainedValue()
        return manager.handleCarbonEvent(event)
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(GlobalHotKeyConfig.self, from: data) {
            self.config = decoded
        } else {
            self.config = GlobalHotKeyConfig()
        }
    }

    deinit {
        unregisterAll()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
    }

    func start() {
        installEventHandlerIfNeeded()
        reapplyAll()
    }

    func setEnabled(_ enabled: Bool, for action: GlobalHotKeyAction) {
        var b = config.binding(for: action)
        b.enabled = enabled
        config.setBinding(b, for: action)
    }

    func setCombo(_ combo: HotKeyCombo, for action: GlobalHotKeyAction) {
        var b = config.binding(for: action)
        b.combo = combo
        config.setBinding(b, for: action)
    }

    private func saveConfig() {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    private func installEventHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }
        var specs = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
        ]
        let userData = Unmanaged.passUnretained(self).toOpaque()
        _ = InstallEventHandler(
            GetApplicationEventTarget(),
            Self.handlerUPP,
            specs.count,
            &specs,
            userData,
            &eventHandlerRef
        )
    }

    private func unregisterAll() {
        for reg in registrations.values {
            UnregisterEventHotKey(reg.ref)
        }
        registrations.removeAll()
        pressedHotKeyIDs.removeAll()
    }

    private func reapplyAll() {
        installEventHandlerIfNeeded()
        unregisterAll()

        var newConflicts: [GlobalHotKeyAction: String] = [:]
        for action in GlobalHotKeyAction.allCases {
            let b = config.binding(for: action)
            guard b.enabled else { continue }

            let id = nextHotKeyID
            nextHotKeyID &+= 1
            if nextHotKeyID == 0 { nextHotKeyID = 1 }

            var ref: EventHotKeyRef?
            let hkID = EventHotKeyID(signature: Self.signature, id: id)
            let status = RegisterEventHotKey(
                b.combo.keyCode,
                b.combo.modifiers,
                hkID,
                GetApplicationEventTarget(),
                OptionBits(kEventHotKeyExclusive),
                &ref
            )
            if status == noErr, let ref {
                registrations[id] = Registration(hotKeyID: id, ref: ref, action: action)
            } else if status == OSStatus(eventHotKeyExistsErr) {
                newConflicts[action] = "热键已被占用"
            } else {
                newConflicts[action] = "注册失败 (\(status))"
            }
        }
        conflicts = newConflicts
    }

    private func handleCarbonEvent(_ event: EventRef) -> OSStatus {
        var hkID = EventHotKeyID()
        let err = GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            &hkID
        )
        guard err == noErr, hkID.signature == Self.signature else {
            return OSStatus(eventNotHandledErr)
        }

        let kind = GetEventKind(event)
        if kind == UInt32(kEventHotKeyReleased) {
            pressedHotKeyIDs.remove(hkID.id)
            return noErr
        }
        if kind == UInt32(kEventHotKeyPressed) {
            guard let reg = registrations[hkID.id] else { return OSStatus(eventNotHandledErr) }
            // HotKeyActivationGate: ignore auto-repeat until released
            guard pressedHotKeyIDs.insert(hkID.id).inserted else { return noErr }
            DispatchQueue.main.async { [weak self] in
                self?.onTrigger?(reg.action)
            }
            return noErr
        }
        return OSStatus(eventNotHandledErr)
    }
}
