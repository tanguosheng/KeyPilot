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

    @discardableResult
    static func moveItem<T>(_ items: inout [T], from sourceIndex: Int, toDropRow dropRow: Int) -> Bool {
        guard items.indices.contains(sourceIndex),
              dropRow >= 0 && dropRow <= items.count else {
            return false
        }
        let targetIndex = sourceIndex < dropRow ? dropRow - 1 : dropRow
        guard targetIndex != sourceIndex,
              targetIndex >= 0 && targetIndex < items.count else {
            return false
        }
        let item = items.remove(at: sourceIndex)
        items.insert(item, at: targetIndex)
        return true
    }

    static func normalizedDropRow(sourceRow: Int, proposedRow: Int, isOnRow: Bool) -> Int {
        guard isOnRow else { return proposedRow }
        return sourceRow < proposedRow ? proposedRow + 1 : proposedRow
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

struct RadialRunningAppSnapshot: Equatable {
    let bundleIdentifier: String?
    let bundlePath: String?
    let isTerminated: Bool
    let isBackgroundOnly: Bool

    init(
        bundleIdentifier: String?,
        bundlePath: String?,
        isTerminated: Bool = false,
        isBackgroundOnly: Bool = false
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.bundlePath = bundlePath
        self.isTerminated = isTerminated
        self.isBackgroundOnly = isBackgroundOnly
    }

    init(_ app: NSRunningApplication) {
        self.bundleIdentifier = app.bundleIdentifier
        self.bundlePath = app.bundleURL?.standardizedFileURL.path
        self.isTerminated = app.isTerminated
        self.isBackgroundOnly = (app.activationPolicy == .prohibited)
    }
}

enum RadialRunningAppMatcher {
    static func currentRunningSnapshots() -> [RadialRunningAppSnapshot] {
        NSWorkspace.shared.runningApplications.map(RadialRunningAppSnapshot.init)
    }

    static func runningIndices(
        for items: [RadialAppItem],
        runningApps: [RadialRunningAppSnapshot]
    ) -> Set<Int> {
        var runningBundleIDs = Set<String>()
        var runningPaths = Set<String>()

        for app in runningApps where !app.isTerminated && !app.isBackgroundOnly {
            if let bundleID = normalizedBundleIdentifier(app.bundleIdentifier) {
                runningBundleIDs.insert(bundleID)
            }
            if let path = normalizedPath(app.bundlePath) {
                runningPaths.insert(path)
            }
        }

        var indices = Set<Int>()
        for (index, item) in items.enumerated() {
            if let bundleID = normalizedBundleIdentifier(item.bundleIdentifier),
               runningBundleIDs.contains(bundleID) {
                indices.insert(index)
                continue
            }
            if let path = normalizedPath(item.appPath),
               runningPaths.contains(path) {
                indices.insert(index)
            }
        }
        return indices
    }

    private static func normalizedBundleIdentifier(_ bundleIdentifier: String?) -> String? {
        guard let trimmed = bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed.lowercased()
    }

    private static func normalizedPath(_ path: String?) -> String? {
        guard let trimmed = path?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return URL(fileURLWithPath: trimmed).standardizedFileURL.path
    }
}
