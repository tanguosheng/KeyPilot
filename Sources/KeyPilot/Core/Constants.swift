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

enum AppMetadata {
    static let appName = "KeyPilot"
    static let authorName = "TGS"
    static let contactEmail = "guosheng.tan.smart@gmail.com"
    static let licenseName = "MIT License"
    static let githubRepoURLString = "https://github.com/tanguosheng/KeyPilot"
    static let githubIssuesURLString = "https://github.com/tanguosheng/KeyPilot/issues"
    /// Atom feed of published releases; unlike api.github.com it is not subject
    /// to the 60 requests/hour anonymous rate limit.
    static let githubReleasesFeedURLString = "https://github.com/tanguosheng/KeyPilot/releases.atom"

    static var versionString: String {
        if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
           !version.isEmpty {
            return version
        }
        return "0.0.7"
    }

    static var githubRepoURL: URL? {
        URL(string: githubRepoURLString)
    }

    static var githubIssuesURL: URL? {
        URL(string: githubIssuesURLString)
    }

    static var mailtoURL: URL? {
        URL(string: "mailto:\(contactEmail)?subject=KeyPilot%20%E5%8F%8D%E9%A6%88")
    }
}
