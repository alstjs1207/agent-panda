import AppKit
import Carbon
import SwiftUI

struct HomeShortcut: Codable, Equatable {
    let keyCode: UInt32
    let modifiers: UInt32
    let keyLabel: String

    static let `default` = HomeShortcut(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey), keyLabel: "Space")
    private static let allowedModifiers = UInt32(cmdKey | optionKey | controlKey | shiftKey)

    var isValid: Bool {
        keyCode < 128 && !keyLabel.isEmpty
            && modifiers & ~Self.allowedModifiers == 0
            && modifiers & UInt32(cmdKey | optionKey | controlKey) != 0
            && ![54, 55, 56, 57, 58, 59, 60, 61, 62, 63].contains(keyCode)
    }

    var displayName: String {
        [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")]
            .filter { modifiers & UInt32($0.0) != 0 }.map(\.1).joined() + keyLabel
    }

    init(keyCode: UInt32, modifiers: UInt32, keyLabel: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.keyLabel = keyLabel
    }

    init?(event: NSEvent) {
        var modifiers: UInt32 = 0
        for (flag, carbon) in [(NSEvent.ModifierFlags.command, cmdKey), (.option, optionKey), (.control, controlKey), (.shift, shiftKey)] {
            if event.modifierFlags.contains(flag) { modifiers |= UInt32(carbon) }
        }
        let labels: [UInt16: String] = [
            36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "Esc", 76: "⌤", 117: "⌦",
            115: "Home", 119: "End", 116: "Page Up", 121: "Page Down",
            123: "←", 124: "→", 125: "↓", 126: "↑",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
            98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
            105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20"
        ]
        // Use the layout's Command mapping for readable shortcuts in input methods
        // such as Korean, and remove Control/Option symbol transformations.
        let characters = event.characters(byApplyingModifiers: .command)
            ?? event.characters(byApplyingModifiers: []) ?? ""
        let label = labels[event.keyCode] ?? characters.uppercased()
        self.init(keyCode: UInt32(event.keyCode), modifiers: modifiers, keyLabel: label)
        guard isValid else { return nil }
    }
}

@MainActor
protocol HomeHotkeyRegistering: AnyObject {
    func register(_ shortcut: HomeShortcut, onTrigger: @escaping () -> Void) -> OSStatus
    func unregister()
}

@MainActor
private final class CarbonHomeHotkey: HomeHotkeyRegistering {
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var callback: (() -> Void)?

    func register(_ shortcut: HomeShortcut, onTrigger: @escaping () -> Void) -> OSStatus {
        if eventHandlerRef == nil {
            var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let selfPtr = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
            let status = InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
                guard let userData else { return noErr }
                let manager = Unmanaged<CarbonHomeHotkey>.fromOpaque(userData).takeUnretainedValue()
                DispatchQueue.main.async { manager.callback?() }
                return noErr
            }, 1, &eventType, selfPtr, &eventHandlerRef)
            guard status == noErr else { return status }
        }

        var newRef: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x4147444B), id: 1)
        let status = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, hotKeyID, GetApplicationEventTarget(), 0, &newRef)
        guard status == noErr else { return status }
        if let ref = hotKeyRef { UnregisterEventHotKey(ref) }
        hotKeyRef = newRef
        callback = onTrigger
        return noErr
    }

    func unregister() {
        if let ref = hotKeyRef { UnregisterEventHotKey(ref); hotKeyRef = nil }
        if let handler = eventHandlerRef { RemoveEventHandler(handler); eventHandlerRef = nil }
        callback = nil
    }
}

@MainActor
final class GlobalHotkeyManager: ObservableObject {
    static let shared = GlobalHotkeyManager()
    static let preferenceKey = "homeShortcut"
    @Published private(set) var shortcut: HomeShortcut
    @Published private(set) var registrationError: String?
    private let defaults: UserDefaults
    private let registrar: HomeHotkeyRegistering
    private var callback: (() -> Void)?
    private var isRegistered = false
    private var isSuspended = false

    init(defaults: UserDefaults = .standard, registrar: HomeHotkeyRegistering? = nil) {
        self.defaults = defaults
        self.registrar = registrar ?? CarbonHomeHotkey()
        if let data = defaults.data(forKey: Self.preferenceKey),
           let saved = try? JSONDecoder().decode(HomeShortcut.self, from: data), saved.isValid {
            shortcut = saved
        } else {
            shortcut = .default
        }
    }

    func start(onTrigger: @escaping () -> Void) {
        callback = onTrigger
        register(shortcut)
    }

    @discardableResult
    func setShortcut(_ candidate: HomeShortcut) -> Bool {
        guard candidate.isValid else {
            registrationError = "⌘, ⌥, ⌃ 중 하나 이상을 다른 키와 함께 눌러 주세요."
            return false
        }
        if isRegistered && candidate.keyCode == shortcut.keyCode && candidate.modifiers == shortcut.modifiers {
            registrationError = nil
        } else {
            guard register(candidate) else { return false }
        }
        shortcut = candidate
        defaults.set(try? JSONEncoder().encode(candidate), forKey: Self.preferenceKey)
        isSuspended = false
        return true
    }

    func suspendForRecording() {
        registrar.unregister()
        isRegistered = false
        isSuspended = true
        registrationError = nil
    }

    func resumeAfterRecording() {
        guard isSuspended else { return }
        isSuspended = false
        register(shortcut)
    }

    @discardableResult
    private func register(_ candidate: HomeShortcut) -> Bool {
        let status = registrar.register(candidate, onTrigger: { [weak self] in self?.callback?() })
        guard status == noErr else {
            registrationError = "\(candidate.displayName)을 등록할 수 없습니다. 다른 앱이나 macOS 단축키와 겹치는지 확인하고 다른 조합을 선택해 주세요. (\(status))"
            return false
        }
        isRegistered = true
        registrationError = nil
        return true
    }
}
