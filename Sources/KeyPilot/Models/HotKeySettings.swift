import Foundation

/// Per-feature enable flag and shortcut, persisted in the app's preferences.
enum HotKeySettings {
    private static func key(_ id: HotKeyID, _ field: String) -> String {
        "hotkey.\(id.rawValue).\(field)"
    }

    static func isEnabled(_ id: HotKeyID) -> Bool {
        guard let number = UserDefaults.standard.object(forKey: key(id, "enabled")) as? NSNumber else {
            return id.defaultEnabled
        }
        return number.boolValue
    }

    static func setEnabled(_ enabled: Bool, for id: HotKeyID) {
        UserDefaults.standard.set(enabled, forKey: key(id, "enabled"))
    }

    static func keyCode(_ id: HotKeyID) -> UInt32 {
        (UserDefaults.standard.object(forKey: key(id, "keyCode")) as? NSNumber)?.uint32Value ?? id.defaultKeyCode
    }

    static func modifiers(_ id: HotKeyID) -> UInt32 {
        (UserDefaults.standard.object(forKey: key(id, "modifiers")) as? NSNumber)?.uint32Value ?? id.defaultModifiers
    }

    static func setShortcut(keyCode: UInt32, modifiers: UInt32, for id: HotKeyID) {
        UserDefaults.standard.set(keyCode, forKey: key(id, "keyCode"))
        UserDefaults.standard.set(modifiers, forKey: key(id, "modifiers"))
    }
}
