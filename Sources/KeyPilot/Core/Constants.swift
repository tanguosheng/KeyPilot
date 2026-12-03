import Carbon
import Foundation

enum HotKeyConstants {
    static let signature: FourCharCode = 0x4B504C54 // 'KPLT'

    /// Sentinel keyCode for a modifier-only trigger (e.g. holding Option alone).
    static let modifierOnlyKeyCode: UInt32 = UInt32.max
}

enum AppIdentifiers {
    static let bundleID = "local.tgs.keypilot"
    static let finderBundleID = "com.apple.finder"
    static let systemSettingsBundleID = "com.apple.systempreferences"
}
