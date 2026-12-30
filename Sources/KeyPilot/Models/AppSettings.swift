import AppKit

enum FinderOpenMode: String, CaseIterable {
    case newWindow = "newWindow"
    case reuseWindowNewTab = "reuseWindowNewTab"

    var title: String {
        switch self {
        case .newWindow: return "每次新建窗口"
        case .reuseWindowNewTab: return "恢复旧窗口并新建标签页"
        }
    }
}

/// General app preferences backed by `UserDefaults.standard`.
enum AppSettings {
    private enum Keys {
        static let statusBarIcon = "ui.showStatusBarIcon"
        static let finderPath = "finder.openPath"
        static let finderOpenMode = "finder.openMode"
        static let finderNewWindowWhenOnlyInOtherSpace = "finder.newWindowWhenOnlyInOtherSpace"
        static let toastHold = "ui.toastHoldMilliseconds"
        static let toastFade = "ui.toastFadeMilliseconds"
        static let toastVisible = "ui.showToast"
        static let toastBackgroundColor = "ui.toastBackgroundColor"
        static let toastTextColor = "ui.toastTextColor"
        static let unminimizeActivatedApp = "behavior.unminimizeActivatedApp"
        static let radialTriggerMode = "radial.triggerMode"
        static let radialLaunchOnRelease = "radial.launchOnRelease"
        static let radialPositionMode = "radial.positionMode"
        static let radialBackgroundColor = "radial.backgroundColor"
        static let radialHoldDelay = "radial.holdDelayMilliseconds"
        static let autoCheckUpdates = "update.autoCheck"
        static let skippedUpdateVersion = "update.skippedVersion"
        static let updateETag = "update.etag"
        static let updateCachedRelease = "update.cachedRelease"
    }

    static let defaultFinderOpenMode: FinderOpenMode = .newWindow
    static let defaultFinderNewWindowWhenOnlyInOtherSpace = true
    static let defaultToastHoldMilliseconds = 600
    static let defaultToastFadeMilliseconds = 200
    static let defaultToastBackgroundColor = NSColor(srgbRed: 0x4C / 255.0,
                                                    green: 0x4C / 255.0,
                                                    blue: 0x4C / 255.0,
                                                    alpha: 1)
    static let defaultToastTextColor = NSColor.white

    static let defaultRadialBackgroundColor = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.22)
    static let defaultRadialHoldDelayMilliseconds = 250
    static let defaultAutoCheckUpdates = true

    // MARK: - General

    static var showsStatusBarIcon: Bool {
        boolValue(forKey: Keys.statusBarIcon, default: true)
    }

    static func setShowsStatusBarIcon(_ visible: Bool) {
        UserDefaults.standard.set(visible, forKey: Keys.statusBarIcon)
    }

    /// Folder opened by the “打开访达” hot key. `nil` means the home folder.
    static var finderPath: String? {
        UserDefaults.standard.string(forKey: Keys.finderPath)
    }

    static func setFinderPath(_ path: String?) {
        if let path {
            UserDefaults.standard.set(path, forKey: Keys.finderPath)
        } else {
            UserDefaults.standard.removeObject(forKey: Keys.finderPath)
        }
    }

    static var finderOpenMode: FinderOpenMode {
        guard let raw = UserDefaults.standard.string(forKey: Keys.finderOpenMode),
              let mode = FinderOpenMode(rawValue: raw) else {
            return defaultFinderOpenMode
        }
        return mode
    }

    static func setFinderOpenMode(_ mode: FinderOpenMode) {
        UserDefaults.standard.set(mode.rawValue, forKey: Keys.finderOpenMode)
    }

    static var finderNewWindowWhenOnlyInOtherSpace: Bool {
        boolValue(forKey: Keys.finderNewWindowWhenOnlyInOtherSpace, default: defaultFinderNewWindowWhenOnlyInOtherSpace)
    }

    static func setFinderNewWindowWhenOnlyInOtherSpace(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: Keys.finderNewWindowWhenOnlyInOtherSpace)
    }

    static var unminimizeActivatedApp: Bool {
        boolValue(forKey: Keys.unminimizeActivatedApp, default: true)
    }

    static func setUnminimizeActivatedApp(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: Keys.unminimizeActivatedApp)
    }

    // MARK: - Toast

    static var showsToast: Bool {
        boolValue(forKey: Keys.toastVisible, default: true)
    }

    static func setShowsToast(_ visible: Bool) {
        UserDefaults.standard.set(visible, forKey: Keys.toastVisible)
    }

    static var toastBackgroundColor: NSColor {
        storedColor(forKey: Keys.toastBackgroundColor, fallback: defaultToastBackgroundColor)
    }

    static func setToastBackgroundColor(_ color: NSColor) {
        store(color, forKey: Keys.toastBackgroundColor)
    }

    static var toastTextColor: NSColor {
        storedColor(forKey: Keys.toastTextColor, fallback: defaultToastTextColor)
    }

    static func setToastTextColor(_ color: NSColor) {
        store(color, forKey: Keys.toastTextColor)
    }

    static var toastHoldMilliseconds: Int {
        clampedInt(forKey: Keys.toastHold, default: defaultToastHoldMilliseconds, min: 0, max: 5000)
    }

    static func setToastHoldMilliseconds(_ value: Int) {
        UserDefaults.standard.set(min(5000, max(0, value)), forKey: Keys.toastHold)
    }

    static var toastFadeMilliseconds: Int {
        clampedInt(forKey: Keys.toastFade, default: defaultToastFadeMilliseconds, min: 0, max: 5000)
    }

    static func setToastFadeMilliseconds(_ value: Int) {
        UserDefaults.standard.set(min(5000, max(0, value)), forKey: Keys.toastFade)
    }

    // MARK: - Radial Launcher

    static var radialTriggerMode: RadialTriggerMode {
        guard let raw = UserDefaults.standard.string(forKey: Keys.radialTriggerMode),
              let mode = RadialTriggerMode(rawValue: raw) else {
            return .hold
        }
        return mode
    }

    static func setRadialTriggerMode(_ mode: RadialTriggerMode) {
        UserDefaults.standard.set(mode.rawValue, forKey: Keys.radialTriggerMode)
    }

    static var radialLaunchOnRelease: Bool {
        boolValue(forKey: Keys.radialLaunchOnRelease, default: false)
    }

    static func setRadialLaunchOnRelease(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: Keys.radialLaunchOnRelease)
    }

    static var radialPositionMode: RadialPositionMode {
        guard let raw = UserDefaults.standard.string(forKey: Keys.radialPositionMode),
              let mode = RadialPositionMode(rawValue: raw) else {
            return .screenCenter
        }
        return mode
    }

    static func setRadialPositionMode(_ mode: RadialPositionMode) {
        UserDefaults.standard.set(mode.rawValue, forKey: Keys.radialPositionMode)
    }

    static var radialBackgroundColor: NSColor {
        storedColor(forKey: Keys.radialBackgroundColor, fallback: defaultRadialBackgroundColor)
    }

    static func setRadialBackgroundColor(_ color: NSColor) {
        store(color, forKey: Keys.radialBackgroundColor)
    }

    static var radialHoldDelayMilliseconds: Int {
        clampedInt(forKey: Keys.radialHoldDelay, default: defaultRadialHoldDelayMilliseconds, min: 0, max: 2000)
    }

    static func setRadialHoldDelayMilliseconds(_ value: Int) {
        UserDefaults.standard.set(min(2000, max(0, value)), forKey: Keys.radialHoldDelay)
    }

    // MARK: - Updates

    static var autoCheckUpdates: Bool {
        boolValue(forKey: Keys.autoCheckUpdates, default: defaultAutoCheckUpdates)
    }

    static func setAutoCheckUpdates(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: Keys.autoCheckUpdates)
    }

    static var skippedUpdateVersion: String? {
        UserDefaults.standard.string(forKey: Keys.skippedUpdateVersion)
    }

    static func setSkippedUpdateVersion(_ version: String?) {
        if let version {
            UserDefaults.standard.set(version, forKey: Keys.skippedUpdateVersion)
        } else {
            UserDefaults.standard.removeObject(forKey: Keys.skippedUpdateVersion)
        }
    }

    static var updateETag: String? {
        UserDefaults.standard.string(forKey: Keys.updateETag)
    }

    static func setUpdateETag(_ etag: String?) {
        if let etag {
            UserDefaults.standard.set(etag, forKey: Keys.updateETag)
        } else {
            UserDefaults.standard.removeObject(forKey: Keys.updateETag)
        }
    }

    static var updateCachedReleaseJSON: Data? {
        UserDefaults.standard.data(forKey: Keys.updateCachedRelease)
    }

    static func setUpdateCachedReleaseJSON(_ data: Data?) {
        if let data {
            UserDefaults.standard.set(data, forKey: Keys.updateCachedRelease)
        } else {
            UserDefaults.standard.removeObject(forKey: Keys.updateCachedRelease)
        }
    }

    // MARK: - UserDefaults Helpers

    private static func boolValue(forKey key: String, default fallback: Bool) -> Bool {
        guard let number = UserDefaults.standard.object(forKey: key) as? NSNumber else {
            return fallback
        }
        return number.boolValue
    }

    private static func clampedInt(forKey key: String, default fallback: Int, min lower: Int, max upper: Int) -> Int {
        guard let number = UserDefaults.standard.object(forKey: key) as? NSNumber else {
            return fallback
        }
        return min(upper, max(lower, number.intValue))
    }

    private static func storedColor(forKey key: String, fallback: NSColor) -> NSColor {
        guard let components = UserDefaults.standard.array(forKey: key) as? [Double],
              components.count == 4 else {
            return fallback
        }
        return NSColor(srgbRed: components[0],
                       green: components[1],
                       blue: components[2],
                       alpha: components[3])
    }

    private static func store(_ color: NSColor, forKey key: String) {
        guard let srgb = color.usingColorSpace(.sRGB) else { return }
        UserDefaults.standard.set(
            [srgb.redComponent, srgb.greenComponent, srgb.blueComponent, srgb.alphaComponent],
            forKey: key
        )
    }
}
