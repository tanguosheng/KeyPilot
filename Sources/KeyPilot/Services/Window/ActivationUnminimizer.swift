import AppKit
import ApplicationServices

/// Restores minimized windows when an app is activated via Cmd+Tab while none
/// of its windows are visible. Finder is skipped so desktop clicks don't pop up windows.
final class ActivationUnminimizer {
    static let shared = ActivationUnminimizer()

    private let queue = DispatchQueue(label: "local.tgs.keypilot.unminimize", qos: .userInitiated)
    private var observer: NSObjectProtocol?

    private init() {}

    func start() {
        guard observer == nil else { return }
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            self?.applicationDidActivate(notification)
        }
    }

    deinit {
        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    private func applicationDidActivate(_ notification: Notification) {
        guard AppSettings.unminimizeActivatedApp,
              PermissionService.isAccessibilityTrusted(),
              let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.processIdentifier != getpid(),
              app.activationPolicy == .regular,
              app.bundleIdentifier != AppIdentifiers.finderBundleID,
              !FocusScheduler.shared.wasActivatedByCascade(pid: app.processIdentifier) else { return }
        let pid = app.processIdentifier
        // Let the switch finish before querying AX.
        queue.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            self?.restoreIfNoVisibleWindow(pid: pid)
        }
    }

    private func gestureModifiersHeld() -> Bool {
        let flags = CGEventSource.flagsState(.combinedSessionState)
        return flags.contains(.maskCommand) || flags.contains(.maskAlternate) || flags.contains(.maskControl)
    }

    private func restoreIfNoVisibleWindow(pid: pid_t) {
        guard AppSettings.unminimizeActivatedApp,
              !gestureModifiersHeld(),
              !MinimizedWindowStore.shared.hasRecentMinimization(pid: pid),
              NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }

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
        guard visibleCount == 0 else { return }
        for window in minimized {
            AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
    }
}
