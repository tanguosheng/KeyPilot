import AppKit

/// Descriptor for a staged shortcut entry used in cross-tab conflict detection.
struct StagedShortcutEntry {
    let id: String
    let title: String
    let keyCode: UInt32
    let modifiers: UInt32
    let isEnabled: Bool
}

protocol SettingsTabDelegate: AnyObject {
    var hostWindow: NSWindow? { get }
    func tabDidMarkChanged()
    func tabDidCommitBuiltInShortcut(for id: HotKeyID, keyCode: UInt32, modifiers: UInt32) -> Bool
    func tabDidCommitCustomShortcut(for itemID: String, keyCode: UInt32, modifiers: UInt32) -> Bool
    func tabWillToggleBuiltInHotKey()
    func tabPresentAlert(_ alert: NSAlert)
    func tabShowToastPreview()
}

/// Uniform interface implemented by each Settings tab page.
protocol SettingsTabPage: AnyObject {
    var tabTitle: String { get }
    var tabSymbolName: String { get }
    func buildView(innerWidth: CGFloat) -> NSView
    func reloadFromSaved()
    func applyDefaults()
    func commitToStorage()
    func endRecording()
    var isRecording: Bool { get }
    var stagedShortcuts: [StagedShortcutEntry] { get }
}

extension SettingsTabPage {
    func endRecording() {}
    var isRecording: Bool { false }
    var stagedShortcuts: [StagedShortcutEntry] { [] }
}
