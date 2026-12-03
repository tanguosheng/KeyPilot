import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    var onOpenSettings: (() -> Void)?

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        onOpenSettings?()
        return true
    }
}
