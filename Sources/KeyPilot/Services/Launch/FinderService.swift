import AppKit

enum FinderService {
    /// AppleScript runs serially off the main thread: the first run may wait for the
    /// Automation permission prompt and must not block the UI.
    private static let scriptQueue = DispatchQueue(label: "local.tgs.keypilot.finder")

    static func openNewWindow() {
        var isDirectory: ObjCBool = false
        let configuredPath = AppSettings.finderPath ?? NSHomeDirectory()
        // A previously chosen folder may have been moved or deleted.
        let path = FileManager.default.fileExists(atPath: configuredPath, isDirectory: &isDirectory) && isDirectory.boolValue
            ? configuredPath
            : NSHomeDirectory()

        let literalPath = appleScriptStringLiteral(path)

        scriptQueue.async {
            // `NSWorkspace.open` only activates an existing window for the same
            // folder, so ask Finder itself for a new window. Finder owns the
            // placement, so the window never moves after it appears.
            let source = """
            tell application "Finder"
                activate
                make new Finder window to (POSIX file "\(literalPath)" as alias)
            end tell
            """
            var error: NSDictionary?
            NSAppleScript(source: source)?.executeAndReturnError(&error)
            guard let error else { return }
            // Only a permission denial (-1743) is guaranteed to happen before any
            // window is created. Other failures may have already opened a window,
            // and falling back there would open the folder a second time.
            guard (error[NSAppleScript.errorNumber] as? Int) == -1743 else { return }
            PermissionService.showAutomationAlertIfNeeded()
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
        }
    }

    private static func appleScriptStringLiteral(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }
}
