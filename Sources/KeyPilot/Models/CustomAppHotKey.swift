import Foundation

struct CustomAppHotKey: Codable, Equatable {
    let id: String
    var appName: String
    var appPath: String
    var bundleIdentifier: String?
    var keyCode: UInt32?
    var modifiers: UInt32?
    var isEnabled: Bool
}

enum CustomAppHotKeyStore {
    private static let storageKey = "customAppHotKeys"

    static func load() -> [CustomAppHotKey] {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let items = try? JSONDecoder().decode([CustomAppHotKey].self, from: data) else {
            return []
        }
        return items
    }

    static func save(_ items: [CustomAppHotKey]) {
        guard let data = try? JSONEncoder().encode(items) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }
}
