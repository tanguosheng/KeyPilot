import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    var settingsController: SettingsWindowController?

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settingsController?.show()
        return true
    }
}
