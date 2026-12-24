import AppKit
import Carbon
import Testing
@testable import AgentDock

@MainActor
private final class TestHomeHotkey: HomeHotkeyRegistering {
    var active: HomeShortcut?
    var rejected: HomeShortcut?
    var callback: (() -> Void)?
    var registrations = 0

    func register(_ shortcut: HomeShortcut, onTrigger: @escaping () -> Void) -> OSStatus {
        registrations += 1
        guard shortcut != rejected else { return OSStatus(eventHotKeyExistsErr) }
        active = shortcut
        callback = onTrigger
        return noErr
    }

    func unregister() { active = nil; callback = nil }
}

struct HomeShortcutTests {
    private let custom = HomeShortcut(keyCode: UInt32(kVK_ANSI_P), modifiers: UInt32(cmdKey | shiftKey), keyLabel: "P")

    @MainActor
    private func withManager(_ run: (GlobalHotkeyManager, TestHomeHotkey, UserDefaults) throws -> Void) throws {
        let suite = "AgentPanda.HomeShortcutTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let registrar = TestHomeHotkey()
        let manager = GlobalHotkeyManager(defaults: defaults, registrar: registrar)
        try run(manager, registrar, defaults)
    }

    @MainActor
    @Test func changesTakeEffectImmediatelyAndSurviveRelaunchAndReset() throws {
        try withManager { manager, registrar, defaults in
            var triggers = 0
            manager.start { triggers += 1 }
            #expect(registrar.active == .default)
            #expect(manager.setShortcut(custom))
            #expect(registrar.active == custom)
            registrar.callback?()
            #expect(triggers == 1)
            let reopened = GlobalHotkeyManager(defaults: defaults, registrar: TestHomeHotkey())
            #expect(reopened.shortcut == custom)
            #expect(manager.setShortcut(.default))
            #expect(GlobalHotkeyManager(defaults: defaults, registrar: TestHomeHotkey()).shortcut == .default)
        }
    }

    @MainActor
    @Test func conflictsKeepThePreviousRegistrationAndSavedPreference() throws {
        try withManager { manager, registrar, defaults in
            manager.start {}
            let saved = defaults.data(forKey: GlobalHotkeyManager.preferenceKey)
            registrar.rejected = custom
            #expect(!manager.setShortcut(custom))
            #expect(manager.shortcut == .default)
            #expect(registrar.active == .default)
            #expect(defaults.data(forKey: GlobalHotkeyManager.preferenceKey) == saved)
            #expect(manager.registrationError != nil)
        }
    }

    @MainActor
    @Test func recordingCanCancelOrSelectTheCurrentShortcut() throws {
        try withManager { manager, registrar, _ in
            manager.start {}
            manager.suspendForRecording()
            #expect(registrar.active == nil)
            registrar.rejected = custom
            #expect(!manager.setShortcut(custom))
            manager.resumeAfterRecording()
            #expect(registrar.active == .default)
            manager.suspendForRecording()
            #expect(manager.setShortcut(.default))
            let count = registrar.registrations
            manager.resumeAfterRecording()
            #expect(registrar.active == .default)
            #expect(registrar.registrations == count)
        }
    }

    @MainActor
    @Test func samePhysicalShortcutDoesNotRegisterTwiceAndInvalidInputKeepsTheOldKey() throws {
        try withManager { manager, registrar, _ in
            manager.start {}
            let renamed = HomeShortcut(keyCode: HomeShortcut.default.keyCode,
                modifiers: HomeShortcut.default.modifiers, keyLabel: "스페이스")
            #expect(manager.setShortcut(renamed))
            #expect(manager.shortcut.displayName == "⌥스페이스")
            #expect(registrar.registrations == 1)
            #expect(!manager.setShortcut(HomeShortcut(keyCode: 0, modifiers: UInt32(shiftKey), keyLabel: "A")))
            #expect(registrar.registrations == 1)
            #expect(manager.shortcut == renamed)
        }
    }

    @MainActor
    @Test func corruptOrUnmodifiedPreferencesFallBackToOptionSpace() throws {
        try withManager { _, _, defaults in
            for data in [Data("invalid".utf8), try JSONEncoder().encode(HomeShortcut(keyCode: 0, modifiers: 0, keyLabel: "A"))] {
                defaults.set(data, forKey: GlobalHotkeyManager.preferenceKey)
                #expect(GlobalHotkeyManager(defaults: defaults, registrar: TestHomeHotkey()).shortcut == .default)
            }
        }
    }

    @MainActor
    @Test func keyCaptureUsesCarbonModifiersAndReadableLabels() throws {
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero,
            modifierFlags: [.command, .shift, .capsLock, .function], timestamp: 0,
            windowNumber: 0, context: nil, characters: "P", charactersIgnoringModifiers: "p",
            isARepeat: false, keyCode: UInt16(kVK_ANSI_P)))
        let shortcut = try #require(HomeShortcut(event: event))
        #expect(shortcut == custom)
        #expect(shortcut.displayName == "⇧⌘P")
        let plain = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero,
            modifierFlags: .shift, timestamp: 0, windowNumber: 0, context: nil,
            characters: "P", charactersIgnoringModifiers: "p", isARepeat: false, keyCode: UInt16(kVK_ANSI_P)))
        #expect(HomeShortcut(event: plain) == nil)
    }
}
