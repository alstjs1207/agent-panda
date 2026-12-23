import AppKit
import Testing
@testable import AgentDock

@MainActor
private final class RecordingHUDWindow: NSWindow {
    var fullscreenToggleCount = 0
    override func makeKeyAndOrderFront(_ sender: Any?) {}
    override func toggleFullScreen(_ sender: Any?) { fullscreenToggleCount += 1 }
}

@Suite(.serialized)
struct HUDWindowTests {
    @MainActor
    @Test func fullscreenPreparationReleasesPinAndEnablesNativeControls() {
        _ = NSApplication.shared
        let window = makeWindow()
        AppLauncher.configureHUDWindow(window, floating: true)
        #expect(window.level == .floating)
        #expect(window.collectionBehavior.contains(.fullScreenAuxiliary))

        AppLauncher.configureHUDWindow(window)
        #expect(window.level == .normal)
        #expect(window.styleMask.contains(.resizable))
        #expect(window.collectionBehavior.contains(.fullScreenPrimary))
        #expect(!window.collectionBehavior.contains(.fullScreenAuxiliary))
        #expect(!window.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(window.standardWindowButton(.zoomButton)?.isEnabled == true)
    }

    @MainActor
    @Test func previewFullscreenWaitsForTheHUDWindowAndConsumesRequestOnce() async {
        _ = NSApplication.shared
        let window = makeWindow()
        var opened = false
        AppLauncher.openHUDInFullScreen { opened = true }
        #expect(opened)
        #expect(window.fullscreenToggleCount == 0)
        AppLauncher.fulfillHUDFullScreenRequest(for: window)
        AppLauncher.fulfillHUDFullScreenRequest(for: window)
        await nextMainTurn()
        #expect(window.fullscreenToggleCount == 1)
        #expect(window.collectionBehavior.contains(.fullScreenPrimary))
    }

    @MainActor
    private func makeWindow() -> RecordingHUDWindow {
        RecordingHUDWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 540),
                           styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
    }

    @MainActor
    private func nextMainTurn() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
    }
}
