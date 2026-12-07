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
        default: return "Key(\(code))"
        }
    }

    static let optSpace = HotKeyCombo(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey))
    static let ctrlOptSpace = HotKeyCombo(keyCode: UInt32(kVK_Space), modifiers: UInt32(controlKey | optionKey))
    static let ctrlOptL = HotKeyCombo(keyCode: UInt32(kVK_ANSI_L), modifiers: UInt32(controlKey | optionKey))
    static let ctrlOptC = HotKeyCombo(keyCode: UInt32(kVK_ANSI_C), modifiers: UInt32(controlKey | optionKey))
    static let ctrlOptK = HotKeyCombo(keyCode: UInt32(kVK_ANSI_K), modifiers: UInt32(controlKey | optionKey))
}

enum GlobalHotKeyAction: String, CaseIterable, Codable, Identifiable {
    case toggleMiniLaunchpad
    case toggleCaffeinate
    case startCleanMode

    var id: String { rawValue }

    var title: String {
        switch self {
        case .toggleMiniLaunchpad: return "微启动台"
        case .toggleCaffeinate: return "切换防休眠"
        case .startCleanMode: return "屏幕清洁"
        }
    }

    var defaultCombo: HotKeyCombo {
        switch self {
        case .toggleMiniLaunchpad: return .optSpace
        case .toggleCaffeinate: return .ctrlOptC
        case .startCleanMode: return .ctrlOptK
        }
    }

    var presetCombos: [HotKeyCombo] {
        switch self {
        case .toggleMiniLaunchpad: return [.optSpace, .ctrlOptSpace, .ctrlOptL]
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
