import AppKit
import CoreGraphics
import Foundation
import UniformTypeIdentifiers

@MainActor
enum AppLauncher {
    static func launch(_ app: ManagedApp, onFailure: @escaping @MainActor (String) -> Void = { _ in }) {
        switch app.launchKind {
        case .macApp:
            launchMacApp(app, onFailure: onFailure)
        case .webApp:
            launchWebApp(app)
        case .cliCommand:
            launchCLICommand(app.target)
        }
    }

    static func openURL(_ s: String) {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        let norm = t.hasPrefix("http") ? t : "https://\(t)"
        if let url = URL(string: norm) { NSWorkspace.shared.open(url) }
    }

    static func openInFinder(_ path: String) {
        NSWorkspace.shared.open(URL(fileURLWithPath: (path as NSString).expandingTildeInPath))
    }

    static func quit(_ app: ManagedApp) {
        if let running = findRunningApplication(for: app) {
            running.terminate()
            return
        }
        let ln = app.name.lowercased(), lt = app.target.lowercased()
        for c in NSWorkspace.shared.runningApplications {
            let n = c.localizedName?.lowercased() ?? "", b = c.bundleIdentifier?.lowercased() ?? ""
            if n == ln || n == lt || b == lt { c.terminate() }
        }
    }

    static func activateRunningApplication(_ running: NSRunningApplication, appURL: URL? = nil,
                                           onFailure: @escaping @MainActor (String) -> Void = { _ in }) {
        let name = running.localizedName ?? "선택한 앱"
        let url = running.bundleURL ?? appURL
        let originalFront = NSWorkspace.shared.frontmostApplication?.processIdentifier
        if running.isHidden { running.unhide() }
        NSApp.yieldActivation(to: running)

        guard hasVisibleWindow(pid: running.processIdentifier), running.activate() else {
            openMacBundle(url, name: name, onFailure: onFailure)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
            guard front != running.processIdentifier, front == originalFront else { return }
            openMacBundle(url, name: name, onFailure: onFailure)
        }
    }

    static func hasVisibleWindow(pid: Int32) -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return true
        }
        for info in list {
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? NSNumber,
                  ownerPID.int32Value == pid else { continue }
            let layer = (info[kCGWindowLayer as String] as? Int) ?? 0
            guard layer == 0 else { continue }
            if let bounds = info[kCGWindowBounds as String] as? [String: Any],
               let w = bounds["Width"] as? Double,
               let h = bounds["Height"] as? Double,
               w >= 120, h >= 80 {
                return true
            }
        }
        return false
    }

    static func findRunningApplication(for app: ManagedApp) -> NSRunningApplication? {
        let runningApps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular || $0.activationPolicy == .accessory
        }
        let resolved = resolveAppURL(for: app)
        let targetPath = (resolved?.path ?? app.appPath).map { canonicalPath($0) }
        let ln = app.name.lowercased()
        let lt = app.target.lowercased()

        // 1. 정확한 .app 번들 경로 일치 (한국어/영어 로컬라이즈 이름 차이와 무관하게 카카오톡 등 정확 매칭)
        if let targetPath {
            if let match = runningApps.first(where: {
                $0.bundleURL.map { canonicalPath($0.path) } == targetPath
            }) {
                return match
            }
        }

        let resolvedBundleID = resolved.flatMap { Bundle(url: $0)?.bundleIdentifier }?.lowercased()
        if let resolvedBundleID, app.launchKind == .macApp {
            return runningApps.first { $0.bundleIdentifier?.lowercased() == resolvedBundleID }
        }
        if let match = runningApps.first(where: { $0.bundleIdentifier?.lowercased() == lt }) { return match }

        // 3. 앱 이름 또는 "Google <Name>" PWA 이름 일치
        if let match = runningApps.first(where: {
            let n = $0.localizedName?.lowercased() ?? ""
            let bundleFile = $0.bundleURL?.deletingPathExtension().lastPathComponent.lowercased() ?? ""
            return n == ln || n == lt || n == "google \(ln)" || bundleFile == ln || bundleFile == "google \(ln)"
        }) {
            return match
        }

        // 4. 웹 앱 PWA 키워드 일치 (예: Chrome Apps의 Gemini)
        if app.launchKind == .webApp {
            if let match = runningApps.first(where: { r in
                guard r.activationPolicy == .regular else { return false }
                let combined = "\(r.localizedName ?? "") \(r.bundleIdentifier ?? "") \(r.bundleURL?.path ?? "")".lowercased()
                guard !combined.contains("agentdock") else { return false }
                return combined.contains(ln) || app.processKeywords.contains { kw in
                    let k = kw.lowercased()
                    return k.count >= 4 && !k.contains(".") && combined.contains(k)
                }
            }) {
                return match
            }
        }

        return nil
    }

    static func resolveInstalledPWAOrAppURL(for app: ManagedApp) -> URL? {
        let home = NSHomeDirectory()
        let candidates = [
            "/Applications/\(app.name).app",
            "/Applications/Google \(app.name).app",
            "\(home)/Applications/\(app.name).app",
            "\(home)/Applications/Google \(app.name).app",
            "\(home)/Applications/Chrome Apps.localized/\(app.name).app",
            "\(home)/Applications/Chrome Apps.localized/Google \(app.name).app",
            "\(home)/Applications/Edge Apps.localized/\(app.name).app",
            "\(home)/Applications/Brave Browser Apps.localized/\(app.name).app"
        ]
        for path in candidates where FileManager.default.fileExists(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }

    private static var iconCache: [String: NSImage] = [:]

    private static func canonicalPath(_ path: String) -> String {
        URL(fileURLWithPath: (path as NSString).expandingTildeInPath).resolvingSymlinksInPath().standardizedFileURL.path
    }

    static func resolveAppURL(for app: ManagedApp) -> URL? {
        var resolved: URL? = nil
        if app.launchKind == .webApp {
            resolved = resolveInstalledPWAOrAppURL(for: app)
        } else if app.launchKind == .macApp {
            if let p = app.appPath.map(canonicalPath), Bundle(path: p)?.executableURL != nil {
                resolved = URL(fileURLWithPath: p, isDirectory: true)
            } else if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.target) {
                resolved = u
            } else if app.target.caseInsensitiveCompare("Codex") == .orderedSame,
                      let codex = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.openai.codex") {
                resolved = codex
            } else {
                let home = NSHomeDirectory()
                for path in [app.target,
                    "/Applications/\(app.target).app",
                    "/Applications/\(app.name).app",
                    "\(home)/Applications/\(app.name).app",
                    "\(home)/Applications/Chrome Apps.localized/\(app.name).app"
                ].map(canonicalPath) where Bundle(path: path)?.executableURL != nil {
                    resolved = URL(fileURLWithPath: path, isDirectory: true)
                    break
                }
                if resolved == nil, !app.target.contains("/"),
                   let path = NSWorkspace.shared.fullPath(forApplication: app.target) ?? NSWorkspace.shared.fullPath(forApplication: app.name) {
                    resolved = URL(fileURLWithPath: canonicalPath(path), isDirectory: true)
                }
            }
        }
        return resolved
    }

    static func icon(for app: ManagedApp) -> NSImage? {
        guard let url = resolveAppURL(for: app) else { return nil }
        if let cached = iconCache[url.path] { return cached }
        let img = NSWorkspace.shared.icon(forFile: url.path)
        iconCache[url.path] = img
        return img
    }

    static func appInfo(from url: URL) -> (name: String, path: String, bundleId: String?)? {
        guard url.pathExtension.lowercased() == "app" else { return nil }
        let bundle = Bundle(url: url)
        let name = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        return (name, url.path, bundle?.bundleIdentifier)
    }

    static func pickLocalApp() -> (name: String, path: String, bundleId: String?)? {
        let panel = NSOpenPanel()
        panel.title = "관리할 Mac 앱 선택"
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return appInfo(from: url)
    }

    static func findHUDWindow() -> NSWindow? {
        let matches = NSApp.windows.filter {
            $0.identifier?.rawValue == "mini-monitor" ||
            $0.title.contains("HUD") ||
            $0.title.contains("3.5")
        }
        return matches.first(where: { $0.isVisible }) ?? matches.first
    }

    private static var pendingHUDFullScreen = false

    static func configureHUDWindow(_ window: NSWindow, floating: Bool = false) {
        window.styleMask.insert(.resizable)
        let pinned = floating && !window.styleMask.contains(.fullScreen)
        window.level = pinned ? .floating : .normal
        window.collectionBehavior = pinned
            ? [.canJoinAllSpaces, .fullScreenAuxiliary]
            : [.fullScreenPrimary, .managed]
        window.standardWindowButton(.zoomButton)?.isEnabled = true
    }

    static func openHUDInFullScreen(_ openWindow: () -> Void) {
        pendingHUDFullScreen = true
        openWindow()
        if let window = findHUDWindow() { fulfillHUDFullScreenRequest(for: window) }
    }

    // The window accessor consumes this after SwiftUI attaches the new HUD window.
    static func fulfillHUDFullScreenRequest(for window: NSWindow) {
        guard pendingHUDFullScreen else { return }
        pendingHUDFullScreen = false
        setHUDFullScreen(true, window: window)
    }

    static func toggleHUDFullScreen(_ window: NSWindow? = nil) {
        guard let window = window ?? findHUDWindow() else { return }
        setHUDFullScreen(!window.styleMask.contains(.fullScreen), window: window)
    }

    static func setHUDFullScreen(_ enabled: Bool, window: NSWindow) {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        guard window.styleMask.contains(.fullScreen) != enabled else { return }
        if enabled { configureHUDWindow(window) }
        DispatchQueue.main.async {
            guard window.styleMask.contains(.fullScreen) != enabled else { return }
            window.toggleFullScreen(nil)
        }
    }

    static func snapMiniWindowToSecondaryScreen() {
        guard let window = findHUDWindow() else { return }
        let screens = NSScreen.screens
        let secondary = screens.dropFirst().min(by: { ($0.frame.width * $0.frame.height) < ($1.frame.width * $1.frame.height) }) ?? NSScreen.main
        if let screen = secondary {
            guard !window.styleMask.contains(.fullScreen) else { return }
            configureHUDWindow(window)
            window.setFrame(screen.visibleFrame, display: true, animate: true)
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        }
    }

    private static func launchWebApp(_ app: ManagedApp) {
        guard let target = AppLaunchKind.webURL(for: app.target) else { return }
        if BrowserTabs.browserVendor(for: target.absoluteString) != nil {
            let ids = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier?.lowercased() })
            DispatchQueue.global(qos: .userInitiated).async {
                let matches = BrowserTabs.scan(runningBundleIDs: ids).tabs.compactMap(\.browserTarget)
                    .filter { $0.url == target.absoluteString }
                if let existing = matches.first(where: \.isSelected) ?? matches.first,
                   (try? BrowserTabs.focus(existing)) != nil {
                    return
                }
                DispatchQueue.main.async { NSWorkspace.shared.open(target) }
            }
        } else if let running = findRunningApplication(for: app) {
            activateRunningApplication(running, appURL: resolveInstalledPWAOrAppURL(for: app))
        } else if let localAppURL = resolveInstalledPWAOrAppURL(for: app) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: localAppURL, configuration: config)
        } else {
            NSWorkspace.shared.open(target)
        }
    }

    private static func launchMacApp(_ app: ManagedApp, onFailure: @escaping @MainActor (String) -> Void) {
        let resolvedURL = resolveAppURL(for: app)
        if let running = findRunningApplication(for: app) {
            activateRunningApplication(running, appURL: resolvedURL, onFailure: onFailure)
        } else {
            openMacBundle(resolvedURL, name: app.name, onFailure: onFailure)
        }
    }

    private static func openMacBundle(_ url: URL?, name: String, onFailure: @escaping @MainActor (String) -> Void) {
        guard let url else {
            onFailure("\(name) 앱을 찾지 못했습니다. 설치 위치를 확인하거나 .app을 다시 등록해 주세요.")
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { app, error in
            guard error != nil || app == nil else { return }
            let detail = error.map { " \($0.localizedDescription)" } ?? ""
            Task { @MainActor in onFailure("\(name) 앱을 열 수 없습니다.\(detail)") }
        }
    }

    private static func launchCLICommand(_ command: String) {
        let escaped = command.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let script = "tell application \"Terminal\"\nactivate\ndo script \"\(escaped)\"\nend tell"
        let task = Process(); task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript"); task.arguments = ["-e", script]; try? task.run()
    }
}
