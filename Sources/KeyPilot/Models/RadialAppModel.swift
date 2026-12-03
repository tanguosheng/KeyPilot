import AppKit
import Foundation

struct RadialAppItem: Codable, Equatable {
    let id: String
    var appName: String
    var appPath: String
    var bundleIdentifier: String?
}

enum RadialTriggerMode: String, CaseIterable {
    case toggle = "toggle"
    case hold = "hold"

    var title: String {
        switch self {
        case .toggle: return "按一下打开 / 关闭"
        case .hold: return "按住打开，松开收起"
        }
    }
}

enum RadialPositionMode: String, CaseIterable {
    case followMouse = "followMouse"
    case screenCenter = "screenCenter"

    var title: String {
        switch self {
        case .followMouse: return "跟随鼠标指针"
        case .screenCenter: return "固定在屏幕中央"
        }
    }
}

enum RadialAppStore {
    private static let storageKey = "radialLauncherApps"

    static func load() -> [RadialAppItem] {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let items = try? JSONDecoder().decode([RadialAppItem].self, from: data) {
            return items
        }
        if UserDefaults.standard.object(forKey: storageKey) != nil {
            return []
        }
        return defaultApps()
    }

    static func save(_ items: [RadialAppItem]) {
        guard let data = try? JSONEncoder().encode(items) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }

    /// Seeds the palette with a handful of built-in macOS apps on first run so
    /// the wheel is immediately usable before the user customizes it.
    private static func defaultApps() -> [RadialAppItem] {
        let bundleIDs = [
            AppIdentifiers.finderBundleID,
            "com.apple.Safari",
            "com.apple.Terminal",
            "com.apple.Notes",
            "com.apple.calculator",
            AppIdentifiers.systemSettingsBundleID,
        ]
        return bundleIDs.compactMap { bundleID in
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
                return nil
            }
            let path = url.path
            let name = FileManager.default.displayName(atPath: path)
            return RadialAppItem(
                id: UUID().uuidString,
                appName: name,
                appPath: path,
                bundleIdentifier: bundleID
            )
        }
    }
}
