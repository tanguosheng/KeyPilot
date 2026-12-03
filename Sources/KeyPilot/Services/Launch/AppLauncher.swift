import AppKit
import ApplicationServices

enum AppLauncher {
    private static let unminimizeQueue = DispatchQueue(
        label: "local.tgs.keypilot.launchunminimize",
        qos: .userInitiated
    )

    static func openSystemSettings() {
        DispatchQueue.main.async {
            if let appURL = NSWorkspace.shared.urlForApplication(
                withBundleIdentifier: AppIdentifiers.systemSettingsBundleID
            ) {
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                NSWorkspace.shared.openApplication(at: appURL, configuration: config, completionHandler: nil)
            } else if let url = URL(string: "x-apple.systempreferences:") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    static func openCustomApp(_ item: CustomAppHotKey) {
        openApplication(path: item.appPath, bundleIdentifier: item.bundleIdentifier)
    }

    static func openRadialApp(_ item: RadialAppItem) {
        openApplication(path: item.appPath, bundleIdentifier: item.bundleIdentifier)
    }

    static func openApplication(path: String, bundleIdentifier: String?) {
        DispatchQueue.main.async {
            let targetURL: URL?
            if FileManager.default.fileExists(atPath: path) {
                targetURL = URL(fileURLWithPath: path)
            } else if let bundleID = bundleIdentifier {
                targetURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            } else {
                targetURL = nil
            }
            guard let url = targetURL else { return }

            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: config) { runningApp, _ in
                guard let app = runningApp else { return }
                if app.isHidden {
                    app.unhide()
                }
                app.activate(options: [.activateIgnoringOtherApps])
                let pid = app.processIdentifier
                unminimizeQueue.asyncAfter(deadline: .now() + 0.08) {
                    restoreMinimizedWindows(pid: pid)
                }
            }
        }
    }

    private static func restoreMinimizedWindows(pid: pid_t) {
        guard PermissionService.isAccessibilityTrusted() else { return }
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, 1.0)
        guard let windows = AXHelper.copyAttribute(appElement, kAXWindowsAttribute as String) as? [AXUIElement],
              !windows.isEmpty else { return }

        var visibleCount = 0
        var minimized: [AXUIElement] = []
        for window in windows {
            if AXHelper.isMinimized(window) {
                minimized.append(window)
            } else {
                visibleCount += 1
            }
        }
        guard visibleCount == 0, !minimized.isEmpty else { return }
        for window in minimized {
            AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        if let first = minimized.first {
            AXUIElementPerformAction(first, kAXRaiseAction as CFString)
            AXUIElementSetAttributeValue(first, kAXMainAttribute as CFString, kCFBooleanTrue)
        }
    }
}
