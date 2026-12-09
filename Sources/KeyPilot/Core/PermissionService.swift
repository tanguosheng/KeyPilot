import AppKit
import ApplicationServices

/// Centralizes Accessibility and Automation permission checks and user prompts.
enum PermissionService {
    enum AutomationPermissionStatus: Equatable {
        case authorized
        case notDetermined
        case denied
        case unavailable

        var isAuthorized: Bool { self == .authorized }

        static func from(osStatus: OSStatus) -> AutomationPermissionStatus {
            switch osStatus {
            case noErr:
                return .authorized
            case OSStatus(errAEEventNotPermitted):
                return .denied
            case OSStatus(errAEEventWouldRequireUserConsent):
                return .notDetermined
            default:
                return .unavailable
            }
        }
    }

    static let accessibilitySettingsURLString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
    static let automationSettingsURLString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"

    private static var hasShownAccessibilityAlert = false
    private static var hasShownAutomationAlert = false

    static func isAccessibilityTrusted(prompt: Bool = false) -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    static func finderAutomationStatus(askUserIfNeeded: Bool = false) -> AutomationPermissionStatus {
        let target = NSAppleEventDescriptor(bundleIdentifier: AppIdentifiers.finderBundleID)
        let status = AEDeterminePermissionToAutomateTarget(
            target.aeDesc,
            typeWildCard,
            typeWildCard,
            askUserIfNeeded
        )
        return AutomationPermissionStatus.from(osStatus: status)
    }

    static func openAccessibilitySettings() {
        openSystemSettings(urlString: accessibilitySettingsURLString)
    }

    static func openAutomationSettings() {
        openSystemSettings(urlString: automationSettingsURLString)
    }

    private static func openSystemSettings(urlString: String) {
        DispatchQueue.main.async {
            guard let url = URL(string: urlString) else { return }
            NSWorkspace.shared.open(url)
        }
    }

    static func showAccessibilityAlertIfNeeded() {
        DispatchQueue.main.async {
            guard !hasShownAccessibilityAlert else { return }
            hasShownAccessibilityAlert = true
            presentSystemSettingsAlert(
                title: "KeyPilot 需要辅助功能权限",
                message: "请在“系统设置 › 隐私与安全性 › 辅助功能”中勾选 KeyPilot，然后重试快捷键。",
                settingsURLString: accessibilitySettingsURLString
            )
        }
    }

    static func showAutomationAlertIfNeeded() {
        DispatchQueue.main.async {
            guard !hasShownAutomationAlert else { return }
            hasShownAutomationAlert = true
            presentSystemSettingsAlert(
                title: "KeyPilot 需要控制“访达”的权限",
                message: "为了每次按快捷键都新开一个访达窗口，需要允许 KeyPilot 自动控制“访达”。请在“系统设置 › 隐私与安全性 › 自动化”中勾选 KeyPilot 下的“访达”，然后重试。",
                settingsURLString: automationSettingsURLString
            )
        }
    }

    private static func presentSystemSettingsAlert(title: String,
                                                   message: String,
                                                   settingsURLString: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "打开系统设置")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: settingsURLString) {
            NSWorkspace.shared.open(url)
        }
    }
}
