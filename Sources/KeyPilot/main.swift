import AppKit
import Carbon
import ApplicationServices
import UniformTypeIdentifiers

// MARK: - Helpers

private let hotKeySignature: FourCharCode = 0x4B504C54 // 'KPLT'
/// Sentinel keyCode for a modifier-only trigger (e.g. holding Command alone).
private let modifierOnlyKeyCode: UInt32 = UInt32.max

private enum HotKeyID: UInt32, CaseIterable {
    case openFinder = 1
    case minimizeFrontWindow = 2
    case toggleDesktop = 3
    case musicPlayPause = 4
    case musicPreviousTrack = 5
    case musicNextTrack = 6
    case openSystemSettings = 7
    case musicVolumeUp = 8
    case musicVolumeDown = 9
    case musicMute = 10
    case radialLauncher = 11

    static let systemCases: [HotKeyID] = [.openFinder, .minimizeFrontWindow, .toggleDesktop]
    static let musicCases: [HotKeyID] = [
        .musicPlayPause,
        .musicPreviousTrack,
        .musicNextTrack,
        .musicVolumeUp,
        .musicVolumeDown,
        .musicMute,
    ]

    var title: String {
        switch self {
        case .openFinder: return "打开访达"
        case .minimizeFrontWindow: return "最小化当前窗口"
        case .toggleDesktop: return "显示桌面"
        case .musicPlayPause: return "播放 / 暂停"
        case .musicPreviousTrack: return "上一曲"
        case .musicNextTrack: return "下一曲"
        case .openSystemSettings: return "打开系统设置"
        case .musicVolumeUp: return "音量增大"
        case .musicVolumeDown: return "音量减小"
        case .musicMute: return "静音 / 取消静音"
        case .radialLauncher: return "打开应用圆盘"
        }
    }

    var defaultKeyCode: UInt32 {
        switch self {
        case .openFinder: return UInt32(kVK_ANSI_E)
        case .minimizeFrontWindow: return UInt32(kVK_Escape)
        case .toggleDesktop: return UInt32(kVK_ANSI_D)
        case .musicPlayPause: return UInt32(kVK_ANSI_G)
        case .musicPreviousTrack: return UInt32(kVK_ANSI_D)
        case .musicNextTrack: return UInt32(kVK_ANSI_F)
        case .openSystemSettings: return UInt32(kVK_ANSI_P)
        case .musicVolumeUp: return UInt32(kVK_UpArrow)
        case .musicVolumeDown: return UInt32(kVK_DownArrow)
        case .musicMute: return UInt32(kVK_ANSI_M)
        case .radialLauncher: return modifierOnlyKeyCode
        }
    }

    var defaultModifiers: UInt32 {
        switch self {
        case .openFinder, .minimizeFrontWindow, .toggleDesktop:
            return UInt32(cmdKey)
        case .musicPlayPause, .musicPreviousTrack, .musicNextTrack,
             .openSystemSettings, .musicVolumeUp, .musicVolumeDown, .musicMute,
             .radialLauncher:
            return UInt32(optionKey)
        }
    }

    var defaultEnabled: Bool {
        switch self {
        case .musicVolumeUp, .musicVolumeDown, .musicMute, .openSystemSettings:
            return false
        default:
            return true
        }
    }
}

/// Per-feature enable flag and shortcut, persisted in the app's preferences.
private enum HotKeySettings {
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

private struct CustomAppHotKey: Codable, Equatable {
    let id: String
    var appName: String
    var appPath: String
    var bundleIdentifier: String?
    var keyCode: UInt32?
    var modifiers: UInt32?
    var isEnabled: Bool
}

private enum CustomAppHotKeyStore {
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

private struct RadialAppItem: Codable, Equatable {
    let id: String
    var appName: String
    var appPath: String
    var bundleIdentifier: String?
}

private enum RadialTriggerMode: String, CaseIterable {
    case toggle = "toggle"
    case hold = "hold"

    var title: String {
        switch self {
        case .toggle: return "按一下打开 / 关闭"
        case .hold: return "按住打开，松开收起"
        }
    }
}

private enum RadialPositionMode: String, CaseIterable {
    case followMouse = "followMouse"
    case screenCenter = "screenCenter"

    var title: String {
        switch self {
        case .followMouse: return "跟随鼠标指针"
        case .screenCenter: return "固定在屏幕中央"
        }
    }
}

private enum RadialAppStore {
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

    /// Seed the palette with a handful of built-in macOS apps on first run so
    /// the wheel is immediately usable before the user customizes it.
    private static func defaultApps() -> [RadialAppItem] {
        let bundleIDs = [
            "com.apple.finder",
            "com.apple.Safari",
            "com.apple.Terminal",
            "com.apple.Notes",
            "com.apple.calculator",
            "com.apple.systempreferences",
        ]
        var items: [RadialAppItem] = []
        for bundleID in bundleIDs {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
                continue
            }
            let path = url.path
            let name = FileManager.default.displayName(atPath: path)
            items.append(RadialAppItem(id: UUID().uuidString,
                                       appName: name,
                                       appPath: path,
                                       bundleIdentifier: bundleID))
        }
        return items
    }
}

/// General app preferences.
private enum AppSettings {
    private static let statusBarIconKey = "ui.showStatusBarIcon"
    private static let finderPathKey = "finder.openPath"

    /// The menu bar icon is shown unless the user turns it off.
    static var showsStatusBarIcon: Bool {
        guard let number = UserDefaults.standard.object(forKey: statusBarIconKey) as? NSNumber else {
            return true
        }
        return number.boolValue
    }

    static func setShowsStatusBarIcon(_ visible: Bool) {
        UserDefaults.standard.set(visible, forKey: statusBarIconKey)
    }

    /// Folder opened by the “打开访达” hot key. `nil` means the home folder.
    static var finderPath: String? {
        UserDefaults.standard.string(forKey: finderPathKey)
    }

    static func setFinderPath(_ path: String) {
        UserDefaults.standard.set(path, forKey: finderPathKey)
    }

    private static let toastHoldKey = "ui.toastHoldMilliseconds"
    private static let toastFadeKey = "ui.toastFadeMilliseconds"
    private static let toastVisibleKey = "ui.showToast"
    private static let toastBackgroundColorKey = "ui.toastBackgroundColor"
    private static let toastTextColorKey = "ui.toastTextColor"

    static let defaultToastHoldMilliseconds = 600
    static let defaultToastFadeMilliseconds = 200
    static let defaultToastBackgroundColor = NSColor(srgbRed: 0x4C / 255.0,
                                                    green: 0x4C / 255.0,
                                                    blue: 0x4C / 255.0,
                                                    alpha: 1)
    static let defaultToastTextColor = NSColor.white

    /// The trigger hint is shown unless the user turns it off.
    static var showsToast: Bool {
        guard let number = UserDefaults.standard.object(forKey: toastVisibleKey) as? NSNumber else {
            return true
        }
        return number.boolValue
    }

    static func setShowsToast(_ visible: Bool) {
        UserDefaults.standard.set(visible, forKey: toastVisibleKey)
    }

    static var toastBackgroundColor: NSColor {
        storedColor(forKey: toastBackgroundColorKey, fallback: defaultToastBackgroundColor)
    }

    static func setToastBackgroundColor(_ color: NSColor) {
        store(color, forKey: toastBackgroundColorKey)
    }

    static var toastTextColor: NSColor {
        storedColor(forKey: toastTextColorKey, fallback: defaultToastTextColor)
    }

    static func setToastTextColor(_ color: NSColor) {
        store(color, forKey: toastTextColorKey)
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
        UserDefaults.standard.set([srgb.redComponent,
                                   srgb.greenComponent,
                                   srgb.blueComponent,
                                   srgb.alphaComponent],
                                  forKey: key)
    }

    /// How long the trigger hint stays fully visible, in milliseconds.
    static var toastHoldMilliseconds: Int {
        guard let number = UserDefaults.standard.object(forKey: toastHoldKey) as? NSNumber else {
            return defaultToastHoldMilliseconds
        }
        return min(5000, max(0, number.intValue))
    }

    static func setToastHoldMilliseconds(_ value: Int) {
        UserDefaults.standard.set(min(5000, max(0, value)), forKey: toastHoldKey)
    }

    /// Fade-out duration of the trigger hint, in milliseconds.
    static var toastFadeMilliseconds: Int {
        guard let number = UserDefaults.standard.object(forKey: toastFadeKey) as? NSNumber else {
            return defaultToastFadeMilliseconds
        }
        return min(5000, max(0, number.intValue))
    }

    static func setToastFadeMilliseconds(_ value: Int) {
        UserDefaults.standard.set(min(5000, max(0, value)), forKey: toastFadeKey)
    }

    private static let unminimizeActivatedAppKey = "behavior.unminimizeActivatedApp"

    /// Restore an app's minimized windows when it is activated while none of
    /// its windows are visible. On by default.
    static var unminimizeActivatedApp: Bool {
        guard let number = UserDefaults.standard.object(forKey: unminimizeActivatedAppKey) as? NSNumber else {
            return true
        }
        return number.boolValue
    }

    static func setUnminimizeActivatedApp(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: unminimizeActivatedAppKey)
    }

    private static let radialTriggerModeKey = "radial.triggerMode"
    private static let radialLaunchOnReleaseKey = "radial.launchOnRelease"
    private static let radialPositionModeKey = "radial.positionMode"
    private static let radialBackgroundColorKey = "radial.backgroundColor"
    private static let radialHoldDelayKey = "radial.holdDelayMilliseconds"

    static let defaultRadialBackgroundColor = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.22)
    static let defaultRadialHoldDelayMilliseconds = 250

    static var radialTriggerMode: RadialTriggerMode {
        guard let raw = UserDefaults.standard.string(forKey: radialTriggerModeKey),
              let mode = RadialTriggerMode(rawValue: raw) else {
            return .hold
        }
        return mode
    }

    static func setRadialTriggerMode(_ mode: RadialTriggerMode) {
        UserDefaults.standard.set(mode.rawValue, forKey: radialTriggerModeKey)
    }

    /// In hold mode, releasing the shortcut while hovering an app launches it.
    static var radialLaunchOnRelease: Bool {
        guard let number = UserDefaults.standard.object(forKey: radialLaunchOnReleaseKey) as? NSNumber else {
            return false
        }
        return number.boolValue
    }

    static func setRadialLaunchOnRelease(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: radialLaunchOnReleaseKey)
    }

    static var radialPositionMode: RadialPositionMode {
        guard let raw = UserDefaults.standard.string(forKey: radialPositionModeKey),
              let mode = RadialPositionMode(rawValue: raw) else {
            return .screenCenter
        }
        return mode
    }

    static func setRadialPositionMode(_ mode: RadialPositionMode) {
        UserDefaults.standard.set(mode.rawValue, forKey: radialPositionModeKey)
    }

    static var radialBackgroundColor: NSColor {
        storedColor(forKey: radialBackgroundColorKey, fallback: defaultRadialBackgroundColor)
    }

    static func setRadialBackgroundColor(_ color: NSColor) {
        store(color, forKey: radialBackgroundColorKey)
    }

    static var radialHoldDelayMilliseconds: Int {
        guard let number = UserDefaults.standard.object(forKey: radialHoldDelayKey) as? NSNumber else {
            return defaultRadialHoldDelayMilliseconds
        }
        return min(2000, max(0, number.intValue))
    }

    static func setRadialHoldDelayMilliseconds(_ value: Int) {
        UserDefaults.standard.set(min(2000, max(0, value)), forKey: radialHoldDelayKey)
    }
}

private var hotKeyRefs: [EventHotKeyRef] = []
private var permissionAlertShown = false

private func isTrusted(prompt: Bool = false) -> Bool {
    let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary
    return AXIsProcessTrustedWithOptions(options)
}

private func showPermissionAlertIfNeeded() {
    guard !permissionAlertShown else { return }
    permissionAlertShown = true
    DispatchQueue.main.async {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "KeyPilot 需要辅助功能权限"
        alert.informativeText = "请在“系统设置 › 隐私与安全性 › 辅助功能”中勾选 KeyPilot，然后重试快捷键。"
        alert.addButton(withTitle: "打开系统设置")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

// MARK: - Shortcut descriptions

private let functionKeyNames: [Int: String] = [
    kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5",
    kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10",
    kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15",
    kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
]

private func layoutCharacter(for keyCode: UInt32) -> String? {
    guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
          let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
        return nil
    }
    let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
    return data.withUnsafeBytes { raw -> String? in
        guard let layout = raw.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return nil }
        var deadKeyState: UInt32 = 0
        var length = 0
        var characters = [UniChar](repeating: 0, count: 8)
        let status = UCKeyTranslate(
            layout,
            UInt16(keyCode),
            UInt16(kUCKeyActionDisplay),
            0,
            UInt32(LMGetKbdType()),
            OptionBits(kUCKeyTranslateNoDeadKeysBit),
            &deadKeyState,
            characters.count,
            &length,
            &characters
        )
        guard status == noErr, length > 0 else { return nil }
        return String(utf16CodeUnits: characters, count: length)
    }
}

private func keyName(for keyCode: UInt32) -> String {
    switch Int(keyCode) {
    case kVK_Escape: return "esc"
    case kVK_Return: return "return"
    case kVK_ANSI_KeypadEnter: return "enter"
    case kVK_Tab: return "tab"
    case kVK_Space: return "space"
    case kVK_Delete: return "delete"
    case kVK_ForwardDelete: return "forward delete"
    case kVK_Home: return "home"
    case kVK_End: return "end"
    case kVK_PageUp: return "page up"
    case kVK_PageDown: return "page down"
    case kVK_LeftArrow: return "←"
    case kVK_RightArrow: return "→"
    case kVK_UpArrow: return "↑"
    case kVK_DownArrow: return "↓"
    default:
        if let name = functionKeyNames[Int(keyCode)] { return name }
        return layoutCharacter(for: keyCode)?.uppercased() ?? "键码 \(keyCode)"
    }
}

private func modifierSymbols(_ modifiers: UInt32) -> String {
    var symbols = ""
    if modifiers & UInt32(controlKey) != 0 { symbols += "⌃" }
    if modifiers & UInt32(optionKey) != 0 { symbols += "⌥" }
    if modifiers & UInt32(shiftKey) != 0 { symbols += "⇧" }
    if modifiers & UInt32(cmdKey) != 0 { symbols += "⌘" }
    return symbols
}

private func shortcutDescription(keyCode: UInt32, modifiers: UInt32) -> String {
    if keyCode == modifierOnlyKeyCode {
        return modifierSymbols(modifiers)
    }
    return modifierSymbols(modifiers) + keyName(for: keyCode)
}

/// Shortcut label for the trigger hint: modifier glyphs and the key rendered in
/// one font, so the whole string stays visually even.
private func shortcutHUDText(keyCode: UInt32, modifiers: UInt32) -> String {
    let symbols = modifierSymbols(modifiers)
    if keyCode == modifierOnlyKeyCode {
        return symbols
    }
    let key = keyName(for: keyCode)
    return symbols.isEmpty ? key : "\(symbols) \(key)"
}

// MARK: - Finder

private var automationAlertShown = false

private func showAutomationAlertIfNeeded() {
    guard !automationAlertShown else { return }
    automationAlertShown = true
    DispatchQueue.main.async {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "KeyPilot 需要控制“访达”的权限"
        alert.informativeText = "为了每次按快捷键都新开一个访达窗口，需要允许 KeyPilot 自动控制“访达”。请在“系统设置 › 隐私与安全性 › 自动化”中勾选 KeyPilot 下的“访达”，然后重试。"
        alert.addButton(withTitle: "打开系统设置")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }
}

private func appleScriptStringLiteral(_ value: String) -> String {
    value
        .replacingOccurrences(of: "\\", with: "\\\\")
        .replacingOccurrences(of: "\"", with: "\\\"")
}

/// AppleScript runs serially off the main thread: the first run may wait for the
/// Automation permission prompt and must not block the UI.
private let finderScriptQueue = DispatchQueue(label: "local.tgs.keypilot.finder")

private func openFinder() {
    var isDirectory: ObjCBool = false
    let configuredPath = AppSettings.finderPath ?? NSHomeDirectory()
    // A previously chosen folder may have been moved or deleted.
    let path = FileManager.default.fileExists(atPath: configuredPath, isDirectory: &isDirectory) && isDirectory.boolValue
        ? configuredPath
        : NSHomeDirectory()

    let literalPath = appleScriptStringLiteral(path)

    finderScriptQueue.async {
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
        guard let error = error else { return }
        // Only a permission denial is guaranteed to happen before any window is
        // created. Other failures may have already opened a window, and falling
        // back there would open the folder a second time.
        guard (error[NSAppleScript.errorNumber] as? Int) == -1743 else { return }
        showAutomationAlertIfNeeded()
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }
}

// MARK: - System Settings

private func openSystemSettings() {
    DispatchQueue.main.async {
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.systempreferences") {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: appURL, configuration: config, completionHandler: nil)
        } else if let url = URL(string: "x-apple.systempreferences:") {
            NSWorkspace.shared.open(url)
        }
    }
}

private func openCustomApp(_ item: CustomAppHotKey) {
    openApplication(path: item.appPath, bundleIdentifier: item.bundleIdentifier)
}

private func openRadialApp(_ item: RadialAppItem) {
    openApplication(path: item.appPath, bundleIdentifier: item.bundleIdentifier)
}

private let appLaunchUnminimizeQueue = DispatchQueue(label: "local.tgs.keypilot.launchunminimize", qos: .userInitiated)

private func restoreMinimizedWindows(pid: pid_t) {
    guard isTrusted() else { return }
    let appElement = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(appElement, 1.0)
    guard let windows = copyAttribute(appElement, kAXWindowsAttribute as String) as? [AXUIElement],
          !windows.isEmpty else { return }

    var visibleCount = 0
    var minimized: [AXUIElement] = []
    for window in windows {
        if isMinimized(window) {
            minimized.append(window)
        } else {
            visibleCount += 1
        }
    }
    guard visibleCount == 0, !minimized.isEmpty else { return }
    for window in minimized {
        AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
    }
    if let first = minimized.first {
        AXUIElementPerformAction(first, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(first, kAXMainAttribute as CFString, kCFBooleanTrue)
    }
}

private func openApplication(path: String, bundleIdentifier: String?) {
    DispatchQueue.main.async {
        let targetURL: URL?
        if FileManager.default.fileExists(atPath: path) {
            targetURL = URL(fileURLWithPath: path)
        } else if let bundleID = bundleIdentifier {
            targetURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        } else {
            targetURL = nil
        }
        guard let url = targetURL else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { runningApp, _ in
            guard let app = runningApp else { return }
            if app.isHidden {
                app.unhide()
            }
            app.activate(options: [.activateIgnoringOtherApps])
            let pid = app.processIdentifier
            appLaunchUnminimizeQueue.asyncAfter(deadline: .now() + 0.08) {
                restoreMinimizedWindows(pid: pid)
            }
        }
    }
}

// MARK: - AX helpers

private func copyAttribute(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
        return nil
    }
    return value
}

private func windowFrame(_ window: AXUIElement) -> CGRect? {
    guard let positionValue = copyAttribute(window, kAXPositionAttribute as String),
          let sizeValue = copyAttribute(window, kAXSizeAttribute as String),
          CFGetTypeID(positionValue) == AXValueGetTypeID(),
          CFGetTypeID(sizeValue) == AXValueGetTypeID() else {
        return nil
    }
    var point = CGPoint.zero
    var size = CGSize.zero
    guard AXValueGetValue(unsafeBitCast(positionValue, to: AXValue.self), .cgPoint, &point),
          AXValueGetValue(unsafeBitCast(sizeValue, to: AXValue.self), .cgSize, &size) else {
        return nil
    }
    return CGRect(origin: point, size: size)
}

private func framesMatch(_ a: CGRect, _ b: CGRect) -> Bool {
    abs(a.origin.x - b.origin.x) <= 3 &&
        abs(a.origin.y - b.origin.y) <= 3 &&
        abs(a.size.width - b.size.width) <= 3 &&
        abs(a.size.height - b.size.height) <= 3
}

private func isMinimized(_ window: AXUIElement) -> Bool {
    guard let value = copyAttribute(window, kAXMinimizedAttribute as String) else { return false }
    return (value as? Bool) ?? false
}

private struct OnScreenWindowInfo {
    let pid: pid_t
    let frame: CGRect
}

private struct DisplayBounds {
    let id: CGDirectDisplayID
    let bounds: CGRect
}

/// All normal on-screen windows in the current space, ordered front to back.
private func onScreenWindows() -> [OnScreenWindowInfo] {
    guard let infos = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
        return []
    }
    var result: [OnScreenWindowInfo] = []
    for info in infos {
        guard let owner = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
              let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue, layer == 0,
              let boundsDictionary = info[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: boundsDictionary as CFDictionary) else {
            continue
        }
        result.append(OnScreenWindowInfo(pid: owner, frame: bounds))
    }
    return result
}

private func activeDisplays() -> [DisplayBounds] {
    var count: UInt32 = 0
    guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
    var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
    guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return [] }
    return ids.prefix(Int(count)).map { DisplayBounds(id: $0, bounds: CGDisplayBounds($0)) }
}

private func squaredDistance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
    let dx = a.x - b.x
    let dy = a.y - b.y
    return dx * dx + dy * dy
}

private func displayID(for frame: CGRect, in displays: [DisplayBounds]) -> CGDirectDisplayID? {
    guard !displays.isEmpty else { return nil }

    var bestID: CGDirectDisplayID?
    var bestArea: CGFloat = 0
    for display in displays {
        let intersection = frame.intersection(display.bounds)
        guard !intersection.isNull else { continue }
        let area = intersection.width * intersection.height
        if area > bestArea {
            bestArea = area
            bestID = display.id
        }
    }
    if let bestID = bestID, bestArea > 0 {
        return bestID
    }

    let center = CGPoint(x: frame.midX, y: frame.midY)
    return displays.min { a, b in
        squaredDistance(CGPoint(x: a.bounds.midX, y: a.bounds.midY), center) <
            squaredDistance(CGPoint(x: b.bounds.midX, y: b.bounds.midY), center)
    }?.id
}

private func isFrontmost(_ pid: pid_t) -> Bool {
    NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
}

private func focusedFrame(of appElement: AXUIElement) -> CGRect? {
    guard let value = copyAttribute(appElement, kAXFocusedWindowAttribute as String),
          CFGetTypeID(value) == AXUIElementGetTypeID() else {
        return nil
    }
    return windowFrame(unsafeBitCast(value, to: AXUIElement.self))
}

/// Finds the window closest to the frame. The app is activated first, which can
/// make it wake from App Nap and can let Stage Manager finish moving the window,
/// so a few short retries are needed instead of a single query.
private func matchingWindow(in appElement: AXUIElement,
                            frame: CGRect,
                            display: CGDirectDisplayID?,
                            displays: [DisplayBounds],
                            isCancelled: () -> Bool) -> AXUIElement? {
    var nearest: AXUIElement?
    var nearestDistance = CGFloat.greatestFiniteMagnitude
    var candidatesOnDisplay = 0
    for attempt in 0..<5 {
        if isCancelled() { return nil }
        let windows = (copyAttribute(appElement, kAXWindowsAttribute as String) as? [AXUIElement]) ?? []
        var closest: AXUIElement?
        var closestDistance = CGFloat.greatestFiniteMagnitude
        var countOnDisplay = 0
        for window in windows {
            guard !isMinimized(window), let rect = windowFrame(window) else { continue }
            if framesMatch(rect, frame) {
                return window
            }
            guard displayID(for: rect, in: displays) == display else { continue }
            countOnDisplay += 1
            let distance = squaredDistance(CGPoint(x: rect.midX, y: rect.midY),
                                           CGPoint(x: frame.midX, y: frame.midY))
            if distance < closestDistance {
                closestDistance = distance
                closest = window
            }
        }
        nearest = closest
        nearestDistance = closestDistance
        candidatesOnDisplay = countOnDisplay
        if attempt < 4 {
            usleep(40_000)
        }
    }
    // The window may have moved slightly while its app was activating. Only use
    // the fallback when it is unambiguous, so a different window is never focused.
    if candidatesOnDisplay == 1 {
        return nearest
    }
    if let nearest = nearest, nearestDistance <= 200 * 200 {
        return nearest
    }
    return nil
}

private func focusWindow(pid: pid_t, frame: CGRect, isCancelled: () -> Bool) {
    guard !isCancelled() else { return }
    guard let app = NSRunningApplication(processIdentifier: pid) else { return }

    let appElement = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(appElement, 1.0)

    // Activate before querying AX: a background app (especially one on another
    // display) may be napping, so its window list can time out, and AX focus
    // changes only stick once the app is frontmost. NSRunningApplication
    // activation is asynchronous and can be ignored by the system, so also use
    // the AX frontmost attribute and wait for the switch to land.
    if app.activationPolicy == .regular, !isFrontmost(pid) {
        _ = app.activate(options: [])
        AXUIElementSetAttributeValue(appElement, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        let deadline = Date().addingTimeInterval(0.4)
        while !isFrontmost(pid) {
            if isCancelled() || Date() >= deadline { break }
            usleep(10_000)
        }
    }

    guard !isCancelled() else { return }
    let displays = activeDisplays()
    let targetDisplay = displayID(for: frame, in: displays)

    guard let target = matchingWindow(in: appElement,
                                      frame: frame,
                                      display: targetDisplay,
                                      displays: displays,
                                      isCancelled: isCancelled) else {
        return
    }
    let targetFrame = windowFrame(target) ?? frame

    // Retry briefly: activation is asynchronous and the window server may still
    // be completing the switch to the other display.
    for attempt in 0..<3 {
        if isCancelled() { return }
        AXUIElementPerformAction(target, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(target, kAXMainAttribute as CFString, kCFBooleanTrue)
        let status = AXUIElementSetAttributeValue(appElement,
                                                  kAXFocusedWindowAttribute as CFString,
                                                  target)
        if status == .success,
           let focused = focusedFrame(of: appElement),
           framesMatch(focused, targetFrame) {
            return
        }
        if attempt < 2 {
            usleep(40_000)
        }
    }
}

// MARK: - Cascade focus scheduling

/// Windows minimized a moment ago. A rapid second press must not pick the same
/// window again while its minimize animation is still on screen.
private final class MinimizedWindowStore {
    private struct Entry {
        let pid: pid_t
        let frame: CGRect
        let date: Date
    }

    private let lock = NSLock()
    private var entries: [Entry] = []
    private let lifetime: TimeInterval = 1.5

    func record(pid: pid_t, frame: CGRect) {
        lock.lock()
        pruneLocked()
        entries.append(Entry(pid: pid, frame: frame, date: Date()))
        lock.unlock()
    }

    func contains(pid: pid_t, frame: CGRect) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        pruneLocked()
        return entries.contains { $0.pid == pid && framesMatch($0.frame, frame) }
    }

    /// True when this app had a window minimized by the cascade just now. Such a
    /// window belongs to the user's active Cmd+Esc gesture and must not be
    /// restored by the auto-unminimize feature.
    func hasRecentMinimization(pid: pid_t) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        pruneLocked()
        let cutoff = Date().addingTimeInterval(-restoreSuppression)
        return entries.contains { $0.pid == pid && $0.date > cutoff }
    }

    /// Kept short so switching back with Cmd+Tab right after minimizing still
    /// restores; the held-modifier guard covers the longer Cmd+Esc gesture.
    private let restoreSuppression: TimeInterval = 0.6

    private func pruneLocked() {
        let now = Date()
        entries.removeAll { now.timeIntervalSince($0.date) > lifetime }
    }
}

private let minimizedWindowStore = MinimizedWindowStore()

/// Front-to-back on-screen windows that can still take part in the cascade.
private func cascadeCandidates(limit: Int) -> [OnScreenWindowInfo] {
    var result: [OnScreenWindowInfo] = []
    for info in onScreenWindows() where info.pid != getpid() {
        if minimizedWindowStore.contains(pid: info.pid, frame: info.frame) { continue }
        result.append(info)
        if result.count == limit { break }
    }
    return result
}

/// Runs focus changes off the hot-key path so minimizing is immediate even when
/// the next window belongs to a napping app on another display.
private final class FocusScheduler {
    private let queue = DispatchQueue(label: "local.tgs.keypilot.focus", qos: .userInteractive)
    private let lock = NSLock()
    private var generation: UInt64 = 0
    private var pendingWork: DispatchWorkItem?
    private var expectedActivations: [pid_t: Date] = [:]
    private var activationObserver: NSObjectProtocol?

    init() {
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            self?.applicationDidActivate(notification)
        }
    }

    deinit {
        if let activationObserver = activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
        }
    }

    /// Focuses the frontmost remaining window after a short quiet period. Rapid
    /// Cmd+Esc presses keep pushing this back, so intermediate apps never flash
    /// to the front. The target is read when the work runs, because presses in
    /// the meantime have already changed which window is frontmost.
    func scheduleFrontWindowFocus() {
        lock.lock()
        generation &+= 1
        let gen = generation
        pendingWork?.cancel()
        lock.unlock()

        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.isCurrent(gen) else { return }
            guard let target = cascadeCandidates(limit: 1).first else {
                self.finish(gen)
                return
            }
            // Mark only when we actually start activating, so a canceled focus
            // never masks a real app switch.
            self.markExpectedActivation(target.pid)
            focusWindow(pid: target.pid, frame: target.frame) { !self.isCurrent(gen) }
            self.finish(gen)
        }
        lock.lock()
        pendingWork = work
        lock.unlock()
        queue.asyncAfter(deadline: .now() + 0.16, execute: work)
    }

    func cancel() {
        lock.lock()
        generation &+= 1
        pendingWork?.cancel()
        pendingWork = nil
        lock.unlock()
    }

    private func isCurrent(_ gen: UInt64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return generation == gen
    }

    private func finish(_ gen: UInt64) {
        lock.lock()
        if generation == gen {
            pendingWork = nil
        }
        lock.unlock()
    }

    private func pruneExpectedActivationsLocked() {
        let now = Date()
        expectedActivations = expectedActivations.filter { $0.value > now }
    }

    private func markExpectedActivation(_ pid: pid_t) {
        lock.lock()
        pruneExpectedActivationsLocked()
        expectedActivations[pid] = Date().addingTimeInterval(1.0)
        lock.unlock()
    }

    private func isExpectedActivation(_ pid: pid_t) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let deadline = expectedActivations[pid], deadline > Date() else {
            expectedActivations[pid] = nil
            return false
        }
        // Keep the entry until it expires: activating an app can emit more than
        // one notification, and both are ours.
        return true
    }

    /// True when the app was brought forward by the cascade itself rather than
    /// by the user switching to it.
    func wasActivatedByCascade(pid: pid_t) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        pruneExpectedActivationsLocked()
        return expectedActivations[pid] != nil
    }

    private func applicationDidActivate(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        // Clicking the Finder desktop does not cancel the cascade.
        if app.bundleIdentifier == "com.apple.finder" { return }
        // This activation was requested by our own focus operation.
        if isExpectedActivation(app.processIdentifier) { return }

        // The user switched to another app: do not pull focus back later.
        cancel()
    }
}

private let focusScheduler = FocusScheduler()

// MARK: - Restore minimized windows on activation

/// Cmd+Tab only activates an app; if every window of that app is minimized the
/// switch appears to do nothing. This observer restores those windows once the
/// activation has landed. Finder is skipped because clicking the desktop also
/// activates it, and popping its windows up there would be surprising.
private final class ActivationUnminimizer {
    private let queue = DispatchQueue(label: "local.tgs.keypilot.unminimize", qos: .userInitiated)
    private var observer: NSObjectProtocol?

    init() {
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            self?.applicationDidActivate(notification)
        }
    }

    deinit {
        if let observer = observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    private func applicationDidActivate(_ notification: Notification) {
        guard AppSettings.unminimizeActivatedApp,
              isTrusted(),
              let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.processIdentifier != getpid(),
              app.activationPolicy == .regular,
              app.bundleIdentifier != "com.apple.finder",
              // Activations caused by the Cmd+Esc cascade are not a user switch.
              !focusScheduler.wasActivatedByCascade(pid: app.processIdentifier) else { return }
        let pid = app.processIdentifier
        // Let the switch finish before querying AX; unminimizing while the
        // activation is still in flight can be dropped by the app.
        queue.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            self?.restoreIfNoVisibleWindow(pid: pid)
        }
    }

    /// While the hot key's modifiers are still down the user is in the middle of
    /// a Cmd+Esc cascade, and restoring would fight it. Cmd+Tab only activates
    /// the app after Command is released, so a real switch is not suppressed.
    private func gestureModifiersHeld() -> Bool {
        let flags = CGEventSource.flagsState(.combinedSessionState)
        return flags.contains(.maskCommand) || flags.contains(.maskAlternate) || flags.contains(.maskControl)
    }

    private func restoreIfNoVisibleWindow(pid: pid_t) {
        // The user may have switched away again before this ran.
        guard AppSettings.unminimizeActivatedApp,
              !gestureModifiersHeld(),
              !minimizedWindowStore.hasRecentMinimization(pid: pid),
              NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }

        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, 1.0)
        guard let windows = copyAttribute(appElement, kAXWindowsAttribute as String) as? [AXUIElement],
              !windows.isEmpty else { return }

        var visibleCount = 0
        var minimized: [AXUIElement] = []
        for window in windows {
            if isMinimized(window) {
                minimized.append(window)
            } else {
                visibleCount += 1
            }
        }
        guard visibleCount == 0 else { return }
        for window in minimized {
            AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
    }
}

private let activationUnminimizer = ActivationUnminimizer()

// MARK: - Minimize front window (Cmd + Esc)

private func resolveWindow(pid: pid_t, frame: CGRect) -> (window: AXUIElement, frame: CGRect)? {
    let appElement = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(appElement, 1.0)

    // The next cascade window is usually the app's own focused window; check it
    // first to avoid walking every window on the hot-key path.
    if let value = copyAttribute(appElement, kAXFocusedWindowAttribute as String),
       CFGetTypeID(value) == AXUIElementGetTypeID() {
        let focused = unsafeBitCast(value, to: AXUIElement.self)
        if !isMinimized(focused), let rect = windowFrame(focused), framesMatch(rect, frame) {
            return (focused, rect)
        }
    }

    let windows = (copyAttribute(appElement, kAXWindowsAttribute as String) as? [AXUIElement]) ?? []
    for window in windows {
        guard !isMinimized(window), let rect = windowFrame(window), framesMatch(rect, frame) else { continue }
        return (window, rect)
    }
    return nil
}

/// Minimizing runs on its own serial queue: AX calls can be slow for a napping
/// app, while the hot key itself must return instantly. Every press re-reads the
/// window list, so a press never depends on a remembered target that rapidly
/// changing focus could invalidate.
private final class MinimizeCascade {
    private let queue = DispatchQueue(label: "local.tgs.keypilot.minimize", qos: .userInteractive)
    private let lock = NSLock()
    private var generation: UInt64 = 0

    func request() {
        guard isTrusted() else {
            showPermissionAlertIfNeeded()
            return
        }
        lock.lock()
        let gen = generation
        lock.unlock()
        queue.async {
            guard self.isCurrent(gen) else { return }
            self.minimizeFrontWindow(generation: gen)
        }
    }

    func cancel() {
        lock.lock()
        generation &+= 1
        lock.unlock()
    }

    private func isCurrent(_ gen: UInt64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return generation == gen
    }

    private func minimizeFrontWindow(generation: UInt64) {
        guard let candidate = cascadeCandidates(limit: 1).first else {
            focusScheduler.cancel()
            return
        }

        // The frame from the window server can lag a window that is still
        // animating, so retry the same window once before giving up. Never skip
        // to a window behind it: that would look like the wrong window vanished.
        for attempt in 0..<2 {
            if attempt > 0 { usleep(60_000) }
            // Cancelling (Show Desktop) must stop work that is already resolving
            // a window, not only the requests still waiting in the queue.
            guard isCurrent(generation) else { return }
            guard let match = resolveWindow(pid: candidate.pid, frame: candidate.frame) else { continue }
            guard isCurrent(generation) else { return }
            guard AXUIElementSetAttributeValue(match.window,
                                               kAXMinimizedAttribute as CFString,
                                               kCFBooleanTrue) == .success else { continue }
            minimizedWindowStore.record(pid: candidate.pid, frame: match.frame)
            focusScheduler.scheduleFrontWindowFocus()
            return
        }
        // Nothing was minimized, so do not pull another app forward: that would
        // look like the focus disappeared without the window being minimized.
        focusScheduler.cancel()
    }
}

private let minimizeCascade = MinimizeCascade()

private func minimizeFrontWindow() {
    minimizeCascade.request()
}

// MARK: - Show desktop toggle (Cmd + D)

// The window server runs its native Show Desktop action as the symbolic hot key
// with id 36. Firing that hot key lets the system move every window aside in one
// coordinated pass and put each back exactly where it was, so neither direction
// shows the per-window z-order flash that minimizing windows one by one caused.
private enum ShowDesktopHotKey {
    private typealias GetValueFn = @convention(c) (Int32,
                                                  UnsafeMutablePointer<UInt16>,
                                                  UnsafeMutablePointer<UInt16>,
                                                  UnsafeMutablePointer<UInt32>) -> Int32

    private static let getValue: GetValueFn? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
              let symbol = dlsym(handle, "CGSGetSymbolicHotKeyValue") else { return nil }
        return unsafeBitCast(symbol, to: GetValueFn.self)
    }()

    /// Key code and modifier flags currently bound to Show Desktop. A plain
    /// function key binding (the default F11) carries the function-key flag,
    /// which the window server requires to recognize the hot key.
    static var binding: (keyCode: CGKeyCode, flags: CGEventFlags) {
        if let getValue {
            var keyEquivalent: UInt16 = 0
            var keyCode: UInt16 = 0
            var modifiers: UInt32 = 0
            if getValue(36, &keyEquivalent, &keyCode, &modifiers) == 0,
               keyCode != 0, keyCode != 0xFFFF {
                return (CGKeyCode(keyCode), CGEventFlags(rawValue: UInt64(modifiers)))
            }
        }
        // Fallback: the system default binding, fn + F11.
        return (CGKeyCode(kVK_F11), .maskSecondaryFn)
    }
}

private final class DesktopToggle {
    private var lastAction = Date.distantPast

    func toggle() {
        guard isTrusted() else {
            showPermissionAlertIfNeeded()
            return
        }
        // Debounce key auto-repeat.
        guard Date().timeIntervalSince(lastAction) > 0.25 else { return }
        lastAction = Date()

        // Cmd+D takes over focus handling; stop any pending Cmd+Esc focus switch.
        minimizeCascade.cancel()
        focusScheduler.cancel()

        DispatchQueue.main.async {
            let binding = ShowDesktopHotKey.binding
            guard let down = CGEvent(keyboardEventSource: nil,
                                     virtualKey: binding.keyCode,
                                     keyDown: true),
                  let up = CGEvent(keyboardEventSource: nil,
                                   virtualKey: binding.keyCode,
                                   keyDown: false) else { return }
            // The synthetic key down must carry the hot key's own flags (fn for
            // F11), not the Cmd the user is still holding for Cmd+D, or the
            // window server will not match it. Restore the live modifier state
            // on key up. Post at the session tap, where symbolic hot keys are
            // recognized.
            let heldFlags = up.flags
            down.flags = binding.flags
            up.flags = heldFlags
            down.post(tap: .cgSessionEventTap)
            up.post(tap: .cgSessionEventTap)
        }
    }
}

private let desktopToggle = DesktopToggle()
private let toastController = ToastController()

// MARK: - Media keys (Option + G / D / F)

private enum MediaKey: UInt32 {
    case volumeUp = 0       // NX_KEYTYPE_SOUND_UP (F12)
    case volumeDown = 1     // NX_KEYTYPE_SOUND_DOWN (F11)
    case mute = 7           // NX_KEYTYPE_MUTE (F10)
    case playPause = 16     // NX_KEYTYPE_PLAY (F8)
    case nextTrack = 19     // NX_KEYTYPE_FAST (F9)
    case previousTrack = 20 // NX_KEYTYPE_REWIND (F7)
}

private func postMediaKeyEvent(_ key: MediaKey, keyDown: Bool) {
    let stateFlag: UInt32 = keyDown ? 0x0a00 : 0x0b00
    let data1 = Int((key.rawValue << 16) | stateFlag)
    guard let event = NSEvent.otherEvent(
        with: .systemDefined,
        location: .zero,
        modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(stateFlag)),
        timestamp: 0,
        windowNumber: 0,
        context: nil,
        subtype: 8,
        data1: data1,
        data2: -1
    ) else { return }
    event.cgEvent?.post(tap: .cghidEventTap)
}

private func sendMediaKey(_ key: MediaKey) {
    guard isTrusted() else {
        showPermissionAlertIfNeeded()
        return
    }
    DispatchQueue.main.async {
        postMediaKeyEvent(key, keyDown: true)
        postMediaKeyEvent(key, keyDown: false)
    }
}

// MARK: - Hot keys

/// One physical press must produce one action. A second event can follow while
/// the key is still down (held-key repeat, key chatter, or a duplicate
/// delivery); those are swallowed. The gate re-arms on the Carbon release event
/// and, as a fallback, once a short poll sees the physical key up. The minimum
/// interval absorbs a bounce whose release is too brief for the poll to see,
/// while staying well below a human double tap.
private final class HotKeyReleaseGate {
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "local.tgs.keypilot.keyrelease", qos: .userInteractive)
    private var isReady = true
    private var lastAccepted: UInt64 = 0
    private var generation: UInt64 = 0
    private var timer: DispatchSourceTimer?

    private let minimumInterval: UInt64 = 80_000_000
    private let pollInterval = DispatchTimeInterval.milliseconds(10)

    /// Returns true once per physical key press.
    func consume(keyCode: UInt32) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let now = DispatchTime.now().uptimeNanoseconds
        guard isReady, now &- lastAccepted >= minimumInterval else { return false }
        isReady = false
        lastAccepted = now
        generation &+= 1
        startPollingLocked(keyCode: keyCode, generation: generation)
        return true
    }

    /// Re-arms from the Carbon release event, which is authoritative.
    func rearm() {
        lock.lock()
        isReady = true
        generation &+= 1
        timer?.cancel()
        timer = nil
        lock.unlock()
    }

    private func startPollingLocked(keyCode: UInt32, generation: UInt64) {
        timer?.cancel()
        let poll = DispatchSource.makeTimerSource(queue: queue)
        poll.schedule(deadline: .now() + pollInterval, repeating: pollInterval)
        poll.setEventHandler { [weak self] in
            guard let self = self else { return }
            guard !CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(keyCode)) else { return }
            self.lock.lock()
            if self.generation == generation {
                self.isReady = true
                self.timer?.cancel()
                self.timer = nil
            }
            self.lock.unlock()
        }
        timer = poll
        poll.resume()
    }
}

private let repeatGates: [HotKeyID: HotKeyReleaseGate] = Dictionary(
    uniqueKeysWithValues: HotKeyID.allCases.map { ($0, HotKeyReleaseGate()) }
)

private let customHotKeyBaseID: UInt32 = 1000
private var registeredCustomHotKeys: [UInt32: CustomAppHotKey] = [:]
private var customRepeatGates: [UInt32: HotKeyReleaseGate] = [:]

private func repeatGate(for id: HotKeyID) -> HotKeyReleaseGate {
    repeatGates[id]!
}

private func hotKeyHandler(_ callRef: EventHandlerCallRef?,
                           _ event: EventRef?,
                           _ userData: UnsafeMutableRawPointer?) -> OSStatus {
    guard let event = event else { return OSStatus(eventNotHandledErr) }
    var hotKeyID = EventHotKeyID()
    let status = GetEventParameter(event,
                                   EventParamName(kEventParamDirectObject),
                                   EventParamType(typeEventHotKeyID),
                                   nil,
                                   MemoryLayout<EventHotKeyID>.size,
                                   nil,
                                   &hotKeyID)
    guard status == noErr else {
        return OSStatus(eventNotHandledErr)
    }

    if let id = HotKeyID(rawValue: hotKeyID.id) {
        // The release event re-arms the gate; only a fresh press runs the action.
        if GetEventKind(event) == UInt32(kEventHotKeyReleased) {
            repeatGate(for: id).rearm()
            if id == .radialLauncher && AppSettings.radialTriggerMode == .hold {
                DispatchQueue.main.async {
                    radialLauncherController.handleHotKeyReleased()
                }
            }
            return noErr
        }
        // A held key keeps producing events; only the first one counts.
        guard repeatGate(for: id).consume(keyCode: HotKeySettings.keyCode(id)) else {
            return noErr
        }
        if id != .radialLauncher {
            showHotKeyToast(id)
        }
        switch id {
        case .openFinder:
            openFinder()
        case .minimizeFrontWindow:
            minimizeFrontWindow()
        case .toggleDesktop:
            desktopToggle.toggle()
        case .musicPlayPause:
            sendMediaKey(.playPause)
        case .musicPreviousTrack:
            sendMediaKey(.previousTrack)
        case .musicNextTrack:
            sendMediaKey(.nextTrack)
        case .openSystemSettings:
            openSystemSettings()
        case .musicVolumeUp:
            sendMediaKey(.volumeUp)
        case .musicVolumeDown:
            sendMediaKey(.volumeDown)
        case .musicMute:
            sendMediaKey(.mute)
        case .radialLauncher:
            let mode = AppSettings.radialTriggerMode
            let keyCode = HotKeySettings.keyCode(.radialLauncher)
            let modifiers = HotKeySettings.modifiers(.radialLauncher)
            DispatchQueue.main.async {
                if mode == .hold {
                    radialLauncherController.showAtMouseLocation(holdMode: true,
                                                                 keyCode: keyCode,
                                                                 modifiers: modifiers)
                } else {
                    radialLauncherController.toggleAtMouseLocation()
                }
            }
        }
        return noErr
    }

    if let custom = registeredCustomHotKeys[hotKeyID.id],
       let keyCode = custom.keyCode,
       let modifiers = custom.modifiers {
        if GetEventKind(event) == UInt32(kEventHotKeyReleased) {
            customRepeatGates[hotKeyID.id]?.rearm()
            return noErr
        }
        guard customRepeatGates[hotKeyID.id]?.consume(keyCode: keyCode) == true else {
            return noErr
        }
        showHotKeyToast(keyCode: keyCode, modifiers: modifiers)
        openCustomApp(custom)
        return noErr
    }

    return OSStatus(eventNotHandledErr)
}

private func showHotKeyToast(_ id: HotKeyID) {
    showHotKeyToast(keyCode: HotKeySettings.keyCode(id), modifiers: HotKeySettings.modifiers(id))
}

private func showHotKeyToast(keyCode: UInt32, modifiers: UInt32) {
    guard AppSettings.showsToast else { return }
    DispatchQueue.main.async {
        toastController.show(keyCode: keyCode, modifiers: modifiers)
    }
}

private func installHotKeyHandler() {
    var eventTypes = [
        EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                      eventKind: UInt32(kEventHotKeyPressed)),
        EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                      eventKind: UInt32(kEventHotKeyReleased)),
    ]
    InstallEventHandler(GetApplicationEventTarget(),
                        hotKeyHandler,
                        eventTypes.count,
                        &eventTypes,
                        nil,
                        nil)
}

/// Detects holding a single modifier key (such as Command) alone for a brief
/// threshold to open the radial palette, and dismisses (or launches) on release.
/// Any other key press, extra modifier, or mouse click before the threshold
/// cancels the pending hold so normal shortcuts like ⌘C / ⌘Tab / ⌘Click stay unaffected.
private final class RadialModifierHoldMonitor {
    private var targetModifier: UInt32 = 0
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var pendingShowWork: DispatchWorkItem?
    private var isHolding = false
    private var triggeredForCurrentHold = false
    private var cancelledForCurrentHold = false

    func configure(enabled: Bool, modifier: UInt32) {
        stop()
        guard enabled, modifier != 0 else { return }
        targetModifier = modifier
        let mask: NSEvent.EventTypeMask = [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            DispatchQueue.main.async {
                self?.handle(event)
            }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            self?.handle(event)
            return event
        }
    }

    func stop() {
        pendingShowWork?.cancel()
        pendingShowWork = nil
        isHolding = false
        triggeredForCurrentHold = false
        cancelledForCurrentHold = false
        targetModifier = 0
        if let m = globalMonitor {
            NSEvent.removeMonitor(m)
            globalMonitor = nil
        }
        if let m = localMonitor {
            NSEvent.removeMonitor(m)
            localMonitor = nil
        }
    }

    private func targetFlag() -> NSEvent.ModifierFlags {
        if targetModifier & UInt32(cmdKey) != 0 { return .command }
        if targetModifier & UInt32(optionKey) != 0 { return .option }
        if targetModifier & UInt32(controlKey) != 0 { return .control }
        if targetModifier & UInt32(shiftKey) != 0 { return .shift }
        return []
    }

    private func handle(_ event: NSEvent) {
        let target = targetFlag()
        guard !target.isEmpty else { return }

        if event.type != .flagsChanged {
            if event.type == .keyDown {
                if triggeredForCurrentHold {
                    triggeredForCurrentHold = false
                    cancelPendingHold()
                    radialLauncherController.dismiss(animated: true)
                } else if isHolding {
                    cancelPendingHold()
                }
            } else if isHolding && !triggeredForCurrentHold {
                // Mouse click before the palette opened cancels the pending hold.
                cancelPendingHold()
            }
            return
        }

        let active = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let targetDown = active.contains(target)
        let onlyTargetDown = (active == target)

        if onlyTargetDown {
            guard !isHolding, !cancelledForCurrentHold else { return }
            isHolding = true
            triggeredForCurrentHold = false
            pendingShowWork?.cancel()
            if AppSettings.radialTriggerMode == .hold {
                let modifier = targetModifier
                let work = DispatchWorkItem { [weak self] in
                    guard let self = self, self.isHolding, !self.cancelledForCurrentHold else { return }
                    let liveActive = NSEvent.modifierFlags.intersection([.command, .option, .control, .shift])
                    guard liveActive == target else {
                        self.cancelPendingHold()
                        return
                    }
                    self.triggeredForCurrentHold = true
                    radialLauncherController.showAtMouseLocation(holdMode: true,
                                                                 keyCode: modifierOnlyKeyCode,
                                                                 modifiers: modifier)
                }
                pendingShowWork = work
                let delay = Double(AppSettings.radialHoldDelayMilliseconds) / 1000.0
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
            }
        } else if !targetDown {
            // Target modifier was released.
            let wasHolding = isHolding
            let wasTriggered = triggeredForCurrentHold
            let wasCancelled = cancelledForCurrentHold
            pendingShowWork?.cancel()
            pendingShowWork = nil
            isHolding = false
            triggeredForCurrentHold = false
            cancelledForCurrentHold = false
            if AppSettings.radialTriggerMode == .hold {
                if wasTriggered {
                    radialLauncherController.handleHotKeyReleased()
                }
            } else if wasHolding && !wasCancelled {
                radialLauncherController.toggleAtMouseLocation()
            }
        } else {
            // Another modifier was added while holding target (e.g. ⌘⇧).
            if triggeredForCurrentHold {
                triggeredForCurrentHold = false
                cancelPendingHold()
                radialLauncherController.dismiss(animated: true)
            } else if isHolding {
                cancelPendingHold()
            }
        }
    }

    private func cancelPendingHold() {
        pendingShowWork?.cancel()
        pendingShowWork = nil
        isHolding = false
        cancelledForCurrentHold = true
    }
}

private let radialModifierHoldMonitor = RadialModifierHoldMonitor()

private func unregisterHotKeys() {
    radialModifierHoldMonitor.stop()
    for ref in hotKeyRefs {
        UnregisterEventHotKey(ref)
    }
    hotKeyRefs.removeAll()
    registeredCustomHotKeys.removeAll()
    customRepeatGates.removeAll()
}

/// Registers only the enabled features with their configured combinations.
/// Returns the titles of features the system refused, normally because another
/// app owns the same combination.
@discardableResult
private func applyHotKeys() -> [String] {
    unregisterHotKeys()
    var failures: [String] = []
    for id in HotKeyID.allCases where HotKeySettings.isEnabled(id) {
        let keyCode = HotKeySettings.keyCode(id)
        let modifiers = HotKeySettings.modifiers(id)
        if id == .radialLauncher && keyCode == modifierOnlyKeyCode {
            radialModifierHoldMonitor.configure(enabled: true, modifier: modifiers)
            continue
        }
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: hotKeySignature, id: id.rawValue)
        let status = RegisterEventHotKey(keyCode,
                                         modifiers,
                                         hotKeyID,
                                         GetApplicationEventTarget(),
                                         0,
                                         &ref)
        if status == noErr, let ref = ref {
            hotKeyRefs.append(ref)
        } else {
            failures.append(id.title)
        }
    }

    let customApps = CustomAppHotKeyStore.load()
    for (index, item) in customApps.enumerated() where item.isEnabled {
        guard let keyCode = item.keyCode, let modifiers = item.modifiers else { continue }
        let carbonID = customHotKeyBaseID + UInt32(index)
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: hotKeySignature, id: carbonID)
        let status = RegisterEventHotKey(keyCode,
                                         modifiers,
                                         hotKeyID,
                                         GetApplicationEventTarget(),
                                         0,
                                         &ref)
        if status == noErr, let ref = ref {
            hotKeyRefs.append(ref)
            registeredCustomHotKeys[carbonID] = item
            customRepeatGates[carbonID] = HotKeyReleaseGate()
        } else {
            failures.append("打开 \(item.appName)")
        }
    }
    return failures
}

// MARK: - Settings UI

@inline(never)
private func nonNilFont(_ font: NSFont) -> NSFont? {
    unsafeBitCast(font, to: Int.self) == 0 ? nil : font
}

@inline(never)
private func nonNilColor(_ color: NSColor) -> NSColor? {
    unsafeBitCast(color, to: Int.self) == 0 ? nil : color
}

private final class ShortcutRecorderView: NSView {
    private static var cachedMonospacedFont: NSFont?

    private static func resolveFont() -> NSFont? {
        if let cached = cachedMonospacedFont {
            return cached
        }
        if let mono = nonNilFont(NSFont.monospacedSystemFont(ofSize: 12, weight: .medium)) {
            cachedMonospacedFont = mono
            return mono
        }
        return NSFont.userFixedPitchFont(ofSize: 12)
            ?? nonNilFont(NSFont.systemFont(ofSize: 12, weight: .medium))
            ?? nonNilFont(NSFont.labelFont(ofSize: 12))
    }
    var keyCode: UInt32 {
        didSet { needsDisplay = true }
    }
    var modifiers: UInt32 {
        didSet { needsDisplay = true }
    }
    var isFunctionEnabled = true {
        didSet { needsDisplay = true }
    }
    var hasShortcut = true {
        didSet { needsDisplay = true }
    }
    var allowsModifierOnly = false
    var onBeginRecording: (() -> Void)?
    var onCommit: ((UInt32, UInt32) -> Bool)?
    var onCancel: (() -> Void)?

    private(set) var isRecording = false
    private var keyMonitor: Any?
    private var pendingSoloModifier: UInt32?

    init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.defaultHigh, for: .horizontal)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        removeKeyMonitor()
    }

    override var acceptsFirstResponder: Bool { isFunctionEnabled }
    override var canBecomeKeyView: Bool { isFunctionEnabled }

    override func resetCursorRects() {
        if isFunctionEnabled {
            addCursorRect(bounds, cursor: .pointingHand)
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard isFunctionEnabled else { return }
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(self)
        beginRecording()
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else {
            super.keyDown(with: event)
            return
        }
        // Normally the local monitor consumes keys first; this is a fallback.
        _ = record(event)
    }

    /// Starts capturing keys. A local monitor is used because AppKit turns some
    /// combinations such as ⌘esc and ⌃esc into `cancelOperation:` instead of
    /// delivering them to `keyDown`, which made them impossible to record.
    private func beginRecording() {
        guard !isRecording else { return }
        isRecording = true
        pendingSoloModifier = nil
        needsDisplay = true
        installKeyMonitor()
        onBeginRecording?()
    }

    /// Stops recording without committing and without reporting a cancel.
    func endRecording() {
        guard isRecording else { return }
        stopRecording()
        if window?.firstResponder === self {
            window?.makeFirstResponder(nil)
        }
    }

    private func stopRecording() {
        removeKeyMonitor()
        isRecording = false
        pendingSoloModifier = nil
        needsDisplay = true
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        let mask: NSEvent.EventTypeMask = allowsModifierOnly ? [.keyDown, .flagsChanged] : [.keyDown]
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            guard let self = self, self.isRecording else { return event }
            // Ignore keys aimed at another window (for example an alert sheet).
            if let eventWindow = event.window, eventWindow !== self.window {
                return event
            }
            if event.type == .flagsChanged {
                return self.recordFlagsChanged(event) ? nil : event
            }
            self.pendingSoloModifier = nil
            return self.record(event) ? nil : event
        }
    }

    private func recordFlagsChanged(_ event: NSEvent) -> Bool {
        guard isRecording, allowsModifierOnly else { return false }
        let active = event.modifierFlags
            .intersection(.deviceIndependentFlagsMask)
            .intersection([.command, .option, .control, .shift])

        if active.isEmpty {
            if let solo = pendingSoloModifier {
                pendingSoloModifier = nil
                guard onCommit?(modifierOnlyKeyCode, solo) ?? false else { return true }
                self.keyCode = modifierOnlyKeyCode
                self.modifiers = solo
                self.hasShortcut = true
                finish(commit: true)
                return true
            }
            return false
        }

        // Track a single modifier key held cleanly by itself.
        if active == .command {
            pendingSoloModifier = UInt32(cmdKey)
        } else if active == .option {
            pendingSoloModifier = UInt32(optionKey)
        } else if active == .control {
            pendingSoloModifier = UInt32(controlKey)
        } else if active == .shift {
            pendingSoloModifier = UInt32(shiftKey)
        } else {
            // Multiple modifiers pressed together -> user is typing a combo.
            pendingSoloModifier = nil
        }
        return false
    }

    private func removeKeyMonitor() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }

    /// Handles one key press. Returns true when the event was consumed.
    private func record(_ event: NSEvent) -> Bool {
        guard isRecording else { return false }
        if event.isARepeat { return true }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let active = flags.intersection([.command, .option, .control, .shift])
        let pressedKeyCode = UInt32(event.keyCode)

        // Escape on its own cancels recording.
        if pressedKeyCode == UInt32(kVK_Escape) && active.isEmpty {
            finish(commit: false)
            return true
        }

        // Function keys work on their own; other keys need ⌘, ⌥ or ⌃.
        let isFunctionKey = functionKeyNames[Int(pressedKeyCode)] != nil
        guard active.contains(.command) || active.contains(.option) || active.contains(.control) || isFunctionKey else {
            NSSound.beep()
            return true
        }

        var carbonModifiers: UInt32 = 0
        if active.contains(.control) { carbonModifiers |= UInt32(controlKey) }
        if active.contains(.option) { carbonModifiers |= UInt32(optionKey) }
        if active.contains(.shift) { carbonModifiers |= UInt32(shiftKey) }
        if active.contains(.command) { carbonModifiers |= UInt32(cmdKey) }

        guard onCommit?(pressedKeyCode, carbonModifiers) ?? false else { return true }
        self.keyCode = pressedKeyCode
        self.modifiers = carbonModifiers
        self.hasShortcut = true
        finish(commit: true)
        return true
    }

    override func resignFirstResponder() -> Bool {
        if isRecording {
            stopRecording()
            onCancel?()
        }
        return true
    }

    private func finish(commit: Bool) {
        endRecording()
        if !commit {
            onCancel?()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.75, dy: 0.75)
        let path = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)

        let fillColor: NSColor
        let strokeColor: NSColor
        if isRecording {
            fillColor = NSColor.controlAccentColor.withAlphaComponent(0.16)
            strokeColor = NSColor.controlAccentColor
        } else if isFunctionEnabled {
            fillColor = NSColor.textBackgroundColor
            strokeColor = NSColor.separatorColor
        } else {
            fillColor = NSColor.controlBackgroundColor.withAlphaComponent(0.6)
            strokeColor = NSColor.separatorColor.withAlphaComponent(0.5)
        }
        fillColor.setFill()
        path.fill()
        strokeColor.setStroke()
        path.lineWidth = isRecording ? 1.5 : 1
        path.stroke()

        let text: String
        let color: NSColor
        if !isFunctionEnabled {
            text = "未启用"
            color = NSColor.tertiaryLabelColor
        } else if isRecording {
            text = "按下快捷键…"
            color = NSColor.controlAccentColor
        } else if !hasShortcut {
            text = "点击设置快捷键"
            color = NSColor.secondaryLabelColor
        } else {
            text = shortcutDescription(keyCode: keyCode, modifiers: modifiers)
            color = NSColor.labelColor
        }
        var attributes: [NSAttributedString.Key: Any] = [:]
        if let font = Self.resolveFont() {
            attributes[.font] = font
        }
        if let foreground = nonNilColor(color) {
            attributes[.foregroundColor] = foreground
        }
        let size = (text as NSString).size(withAttributes: attributes)
        let point = NSPoint(x: (bounds.width - size.width) / 2,
                            y: (bounds.height - size.height) / 2)
        (text as NSString).draw(at: point, withAttributes: attributes)
    }
}

private final class SaveNoticeView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.backgroundColor = NSColor(srgbRed: 0.16, green: 0.16, blue: 0.16, alpha: 0.90).cgColor
        layer?.cornerRadius = 10
        layer?.masksToBounds = true
        isHidden = true
        alphaValue = 0

        let stack = NSStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 8

        if let symbol = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 16, weight: .medium)) {
            let iconView = NSImageView(image: symbol)
            iconView.contentTintColor = .systemGreen
            stack.addArrangedSubview(iconView)
        }

        let label = NSTextField(labelWithString: "保存成功")
        label.font = .systemFont(ofSize: 14, weight: .medium)
        label.textColor = .white
        stack.addArrangedSubview(label)

        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -20),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

private struct DiscoveredApp {
    let appName: String
    let appPath: String
    let bundleIdentifier: String?
    let isAlreadyAdded: Bool
}

private final class RadialAppPickerSheetController: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    private let sheetWindow: NSWindow
    private let searchField = NSSearchField()
    private let tableView = NSTableView()
    private let countLabel = NSTextField(labelWithString: "")
    private let addButton: NSButton

    private let allApps: [DiscoveredApp]
    private var filteredApps: [DiscoveredApp] = []
    private var selectedPaths: Set<String> = []
    private var iconCache: [String: NSImage] = [:]

    private let onConfirm: ([DiscoveredApp]) -> Void
    private let onBrowseFiles: () -> Void
    private weak var parentWindow: NSWindow?

    init(existingPaths: Set<String>,
         onConfirm: @escaping ([DiscoveredApp]) -> Void,
         onBrowseFiles: @escaping () -> Void) {
        self.allApps = Self.discoverInstalledApps(existingPaths: existingPaths)
        self.filteredApps = self.allApps
        self.onConfirm = onConfirm
        self.onBrowseFiles = onBrowseFiles

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 460),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.title = "添加圆盘应用"
        self.sheetWindow = window
        self.addButton = NSButton(title: "添加", target: nil, action: nil)
        super.init()

        addButton.target = self
        addButton.action = #selector(confirmSelection)
        addButton.bezelStyle = .rounded
        addButton.keyEquivalent = "\r"
        addButton.isEnabled = false

        buildUI()
        updateCountLabel()
    }

    func present(on parent: NSWindow) {
        parentWindow = parent
        parent.beginSheet(sheetWindow, completionHandler: nil)
        sheetWindow.makeFirstResponder(searchField)
    }

    private func buildUI() {
        guard let content = sheetWindow.contentView else { return }

        let titleLabel = NSTextField(labelWithString: "勾选要添加到应用圆盘的应用（可多选）")
        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        searchField.placeholderString = "搜索应用名称…"
        searchField.delegate = self
        searchField.translatesAutoresizingMaskIntoConstraints = false

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("AppColumn"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.rowHeight = 32
        tableView.selectionHighlightStyle = .none
        tableView.usesAlternatingRowBackgroundColors = false
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.action = #selector(tableRowClicked)

        let scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.borderType = .bezelBorder
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.documentView = tableView

        let browseButton = NSButton(title: "浏览其他位置…", target: self, action: #selector(browseFiles))
        browseButton.bezelStyle = .rounded
        browseButton.toolTip = "从任意目录选择 .app 应用（按住 ⌘ 或 ⇧ 可多选）"

        countLabel.font = .systemFont(ofSize: 12)
        countLabel.textColor = .secondaryLabelColor
        countLabel.setContentHuggingPriority(.defaultHigh, for: .horizontal)

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let cancelButton = NSButton(title: "取消", target: self, action: #selector(cancel))
        cancelButton.bezelStyle = .rounded
        cancelButton.keyEquivalent = "\u{1b}"

        let bottomBar = NSStackView(views: [browseButton, spacer, countLabel, cancelButton, addButton])
        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        bottomBar.orientation = .horizontal
        bottomBar.alignment = .centerY
        bottomBar.spacing = 8

        content.addSubview(titleLabel)
        content.addSubview(searchField)
        content.addSubview(scrollView)
        content.addSubview(bottomBar)

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            titleLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 18),
            titleLabel.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -18),

            searchField.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 10),
            searchField.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 18),
            searchField.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -18),

            scrollView.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 10),
            scrollView.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 18),
            scrollView.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -18),
            scrollView.bottomAnchor.constraint(equalTo: bottomBar.topAnchor, constant: -14),

            bottomBar.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 18),
            bottomBar.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -18),
            bottomBar.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
        ])
    }

    func controlTextDidChange(_ obj: Notification) {
        let query = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty {
            filteredApps = allApps
        } else {
            filteredApps = allApps.filter {
                $0.appName.localizedCaseInsensitiveContains(query)
                    || ($0.bundleIdentifier?.localizedCaseInsensitiveContains(query) ?? false)
            }
        }
        tableView.reloadData()
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        filteredApps.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard filteredApps.indices.contains(row) else { return nil }
        let app = filteredApps[row]

        let cell = NSView()

        let checkbox = NSButton(checkboxWithTitle: "", target: self, action: #selector(toggleCheckbox(_:)))
        checkbox.translatesAutoresizingMaskIntoConstraints = false
        checkbox.tag = row
        if app.isAlreadyAdded {
            checkbox.state = .on
            checkbox.isEnabled = false
        } else {
            checkbox.state = selectedPaths.contains(app.appPath) ? .on : .off
            checkbox.isEnabled = true
        }

        let icon: NSImage
        if let cached = iconCache[app.appPath] {
            icon = cached
        } else {
            let loaded = NSWorkspace.shared.icon(forFile: app.appPath)
            loaded.size = NSSize(width: 20, height: 20)
            iconCache[app.appPath] = loaded
            icon = loaded
        }
        let iconView = NSImageView(image: icon)
        iconView.translatesAutoresizingMaskIntoConstraints = false

        let nameLabel = NSTextField(labelWithString: app.appName)
        nameLabel.font = .systemFont(ofSize: 13)
        nameLabel.textColor = app.isAlreadyAdded ? .secondaryLabelColor : .labelColor
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.translatesAutoresizingMaskIntoConstraints = false

        cell.addSubview(checkbox)
        cell.addSubview(iconView)
        cell.addSubview(nameLabel)

        var constraints: [NSLayoutConstraint] = [
            checkbox.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 8),
            checkbox.centerYAnchor.constraint(equalTo: cell.centerYAnchor),

            iconView.leadingAnchor.constraint(equalTo: checkbox.trailingAnchor, constant: 4),
            iconView.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 20),
            iconView.heightAnchor.constraint(equalToConstant: 20),

            nameLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
            nameLabel.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ]

        if app.isAlreadyAdded {
            let badge = NSTextField(labelWithString: "已添加")
            badge.font = .systemFont(ofSize: 11)
            badge.textColor = .tertiaryLabelColor
            badge.translatesAutoresizingMaskIntoConstraints = false
            badge.setContentHuggingPriority(.required, for: .horizontal)
            cell.addSubview(badge)
            constraints.append(contentsOf: [
                badge.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -10),
                badge.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: badge.leadingAnchor, constant: -8),
            ])
        } else {
            constraints.append(nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -10))
        }

        NSLayoutConstraint.activate(constraints)
        return cell
    }

    @objc private func toggleCheckbox(_ sender: NSButton) {
        toggleApp(at: sender.tag)
    }

    @objc private func tableRowClicked() {
        let row = tableView.clickedRow
        guard row >= 0 else { return }
        toggleApp(at: row)
    }

    private func toggleApp(at row: Int) {
        guard filteredApps.indices.contains(row) else { return }
        let app = filteredApps[row]
        guard !app.isAlreadyAdded else { return }
        if selectedPaths.contains(app.appPath) {
            selectedPaths.remove(app.appPath)
        } else {
            selectedPaths.insert(app.appPath)
        }
        tableView.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: 0))
        updateCountLabel()
    }

    private func updateCountLabel() {
        let count = selectedPaths.count
        countLabel.stringValue = count > 0 ? "已选 \(count) 个" : ""
        addButton.isEnabled = count > 0
    }

    @objc private func confirmSelection() {
        let chosen = allApps.filter { selectedPaths.contains($0.appPath) }
        dismissSheet()
        onConfirm(chosen)
    }

    @objc private func browseFiles() {
        dismissSheet()
        onBrowseFiles()
    }

    @objc private func cancel() {
        dismissSheet()
    }

    private func dismissSheet() {
        if let parent = parentWindow {
            parent.endSheet(sheetWindow)
        } else {
            sheetWindow.orderOut(nil)
        }
    }

    private static func discoverInstalledApps(existingPaths: Set<String>) -> [DiscoveredApp] {
        let fm = FileManager.default
        let searchRoots = [
            "/Applications",
            "/System/Applications",
            (NSHomeDirectory() as NSString).appendingPathComponent("Applications"),
        ]

        var seenPaths: Set<String> = []
        var result: [DiscoveredApp] = []

        func collectApp(at url: URL) {
            let path = url.standardizedFileURL.path
            guard !seenPaths.contains(path), fm.fileExists(atPath: path) else { return }
            seenPaths.insert(path)
            let name = fm.displayName(atPath: path)
            let bundleID = Bundle(url: url)?.bundleIdentifier
            result.append(DiscoveredApp(
                appName: name,
                appPath: path,
                bundleIdentifier: bundleID,
                isAlreadyAdded: existingPaths.contains(path)
            ))
        }

        func scanDirectory(_ dirPath: String, depth: Int) {
            guard depth >= 0 else { return }
            let dirURL = URL(fileURLWithPath: dirPath)
            guard let entries = try? fm.contentsOfDirectory(
                at: dirURL,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else { return }
            for entry in entries {
                if entry.pathExtension.lowercased() == "app" {
                    collectApp(at: entry)
                } else if depth > 0,
                          (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                    scanDirectory(entry.path, depth: depth - 1)
                }
            }
        }

        for root in searchRoots {
            scanDirectory(root, depth: 1)
        }
        collectApp(at: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"))

        result.sort { $0.appName.localizedStandardCompare($1.appName) == .orderedAscending }
        return result
    }
}

private final class SettingsWindowController: NSWindowController, NSWindowDelegate, NSTextFieldDelegate {
    private var recorders: [HotKeyID: ShortcutRecorderView] = [:]
    private var checkboxes: [HotKeyID: NSSwitch] = [:]
    private var customRecorders: [String: ShortcutRecorderView] = [:]
    private var pendingCustomApps: [CustomAppHotKey] = CustomAppHotKeyStore.load()
    private var builtInSystemSettingsRow: NSStackView?
    private var customAppsListStack: NSStackView?
    private var customAppsEmptyLabel: NSTextField?
    private var pendingRadialApps: [RadialAppItem] = RadialAppStore.load()
    private var radialAppsListStack: NSStackView?
    private var radialAppsEmptyLabel: NSTextField?
    private var radialTriggerModePopup: NSPopUpButton?
    private var radialPositionModePopup: NSPopUpButton?
    private var radialLaunchOnReleaseCheckbox: NSButton?
    private var radialHoldDelayField: NSTextField?
    private var radialBackgroundWell: NSColorWell?
    private var radialAppPicker: RadialAppPickerSheetController?
    private var finderTargetLabel: NSTextField?
    private var toastHoldField: NSTextField?
    private var toastFadeField: NSTextField?
    private var toastCheckbox: NSButton?
    private var toastBackgroundWell: NSColorWell?
    private var toastTextWell: NSColorWell?
    private var statusIconCheckbox: NSButton?
    private var unminimizeCheckbox: NSButton?
    private var saveButton: NSButton?
    private var tabControl: NSSegmentedControl?
    private var tabView: NSTabView?
    private var saveNoticeView: SaveNoticeView?
    private var saveNoticeHideWorkItem: DispatchWorkItem?
    private var saveNoticeGeneration = 0
    private var pendingFinderPath: String? = AppSettings.finderPath
    private var hasUnsavedChanges = false {
        didSet { saveButton?.isEnabled = hasUnsavedChanges }
    }
    weak var statusBarController: StatusBarController?

    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 500),
                              styleMask: [.titled, .closable],
                              backing: .buffered,
                              defer: false)
        window.title = "KeyPilot 设置"
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
        window.delegate = self
        buildContent()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Closing without saving discards staged changes; global hot keys that were
    /// unregistered for recording must be registered again.
    func windowWillClose(_ notification: Notification) {
        hideSaveNoticeImmediately()
        NSColorPanel.shared.close()
        reloadFromSaved()
    }

    func show() {
        guard let window = window else { return }
        // Reopening after a close starts from the saved values; bringing an
        // already visible window forward must keep staged edits.
        if !window.isVisible {
            reloadFromSaved()
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func controlTextDidChange(_ obj: Notification) {
        markChanged()
    }

    private static let contentWidth: CGFloat = 560
    private static let contentInset: CGFloat = 22

    private func buildContent() {
        guard let content = window?.contentView else { return }

        let innerWidth = Self.contentWidth - Self.contentInset * 2

        let root = NSStackView()
        root.translatesAutoresizingMaskIntoConstraints = false
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 16

        let tabControl = NSSegmentedControl(
            labels: ["窗口与系统", "音乐控制", "应用启动", "应用圆盘", "软件设置"],
            trackingMode: .selectOne,
            target: self,
            action: #selector(switchTab(_:))
        )
        tabControl.segmentDistribution = .fillEqually
        tabControl.selectedSegment = 0
        tabControl.translatesAutoresizingMaskIntoConstraints = false
        self.tabControl = tabControl

        var shortcutRows: [NSView] = [makeHeaderRow()]
        for id in HotKeyID.systemCases {
            shortcutRows.append(makeRow(for: id))
            if id == .openFinder {
                shortcutRows.append(makeFinderTargetRow())
            }
        }
        let shortcutsSection = makeSection("窗口与系统快捷键", rows: shortcutRows)

        let unminimizeCheckbox = NSButton(checkboxWithTitle: "切换应用时自动展开最小化窗口",
                                          target: self,
                                          action: #selector(toggleUnminimizeOnActivate(_:)))
        unminimizeCheckbox.state = AppSettings.unminimizeActivatedApp ? .on : .off
        unminimizeCheckbox.toolTip = "切换到已最小化的应用时，自动恢复它的窗口；访达不处理，避免点击桌面时误触发"
        self.unminimizeCheckbox = unminimizeCheckbox
        let unminimizeHintRow = makeIndentedHint(
            "用 ⌘Tab 等方式切到已最小化的应用时，自动把窗口弹出来（访达除外）。",
            maxWidth: innerWidth - 25
        )
        let behaviorSection = makeSection("窗口行为", rows: [unminimizeCheckbox, unminimizeHintRow])

        var musicRows: [NSView] = [makeHeaderRow()]
        musicRows.append(contentsOf: HotKeyID.musicCases.map { makeRow(for: $0) })
        let musicHint = NSTextField(wrappingLabelWithString:
            "全局生效，通过系统媒体键控制当前活跃的音乐软件（Apple Music、网易云音乐、QQ音乐、Spotify 等）。")
        musicHint.font = .systemFont(ofSize: 11)
        musicHint.textColor = .secondaryLabelColor
        musicHint.preferredMaxLayoutWidth = innerWidth
        musicRows.append(musicHint)
        let musicSection = makeSection("音乐快捷键", rows: musicRows)

        let showToastCheckbox = NSButton(checkboxWithTitle: "显示触发提示",
                                         target: self,
                                         action: #selector(toggleToast(_:)))
        showToastCheckbox.state = AppSettings.showsToast ? .on : .off
        showToastCheckbox.toolTip = "快捷键触发时在屏幕中央短暂显示该快捷键"
        toastCheckbox = showToastCheckbox
        let toastHintRow = makeIndentedHint(
            "按下快捷键时，在屏幕中央短暂显示当前快捷键。",
            maxWidth: innerWidth - 25
        )
        let toastSection = makeSection("触发提示", rows: [
            showToastCheckbox,
            toastHintRow,
            makeToastRow(),
            makeToastColorRow(),
        ])

        let customAppsSection = makeCustomAppsSection(innerWidth: innerWidth)
        let radialLauncherSection = makeRadialLauncherSection(innerWidth: innerWidth)

        let showIconCheckbox = NSButton(checkboxWithTitle: "在菜单栏显示图标",
                                        target: self,
                                        action: #selector(toggleStatusBarIcon(_:)))
        showIconCheckbox.state = AppSettings.showsStatusBarIcon ? .on : .off
        showIconCheckbox.toolTip = "关闭后应用仍在后台运行；再次打开 KeyPilot 即可进入设置界面"
        statusIconCheckbox = showIconCheckbox
        let statusIconHintRow = makeIndentedHint(
            "关闭后应用仍在后台运行，再次打开 KeyPilot 即可进入设置界面。",
            maxWidth: innerWidth - 25
        )
        let menuSection = makeSection("菜单栏", rows: [showIconCheckbox, statusIconHintRow])

        let tabConfigs: [(sections: [NSView], fillHeight: Bool)] = [
            ([shortcutsSection, behaviorSection], false),
            ([musicSection], false),
            ([customAppsSection], true),
            ([radialLauncherSection], true),
            ([toastSection, menuSection], false),
        ]
        var tabContainers: [NSView] = []
        var measuredHeights: [CGFloat] = []
        for config in tabConfigs {
            let pair = makeTabContainer(sections: config.sections, width: innerWidth, fillHeight: config.fillHeight)
            tabContainers.append(pair.container)
            if !config.fillHeight {
                measuredHeights.append(pair.stack.fittingSize.height)
            }
        }
        let maxTabHeight = max(ceil(measuredHeights.max() ?? 260) + 6, 400)

        let tabView = NSTabView()
        tabView.tabViewType = .noTabsNoBorder
        tabView.translatesAutoresizingMaskIntoConstraints = false
        for (index, container) in tabContainers.enumerated() {
            let item = NSTabViewItem(identifier: index)
            item.view = container
            tabView.addTabViewItem(item)
        }
        tabView.selectTabViewItem(at: 0)
        self.tabView = tabView

        root.addArrangedSubview(tabControl)
        tabControl.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true

        root.addArrangedSubview(tabView)
        tabView.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        tabView.heightAnchor.constraint(equalToConstant: maxTabHeight).isActive = true

        let divider = NSBox()
        divider.boxType = .separator
        root.addArrangedSubview(divider)
        divider.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        root.setCustomSpacing(12, after: divider)

        let note = NSTextField(wrappingLabelWithString:
            "点击快捷键后按下新的组合键，按 Esc 取消。所有修改需点击“保存”才会生效；直接关闭窗口会放弃未保存的修改。")
        note.font = .systemFont(ofSize: 11)
        note.textColor = .secondaryLabelColor
        note.preferredMaxLayoutWidth = innerWidth
        root.addArrangedSubview(note)
        note.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        root.setCustomSpacing(14, after: note)

        let resetButton = NSButton(title: "恢复默认", target: self, action: #selector(resetDefaults))
        resetButton.bezelStyle = .rounded
        let quitButton = NSButton(title: "退出", target: self, action: #selector(quitApp))
        quitButton.bezelStyle = .rounded
        quitButton.toolTip = "退出后快捷键将停止，直到重新打开应用或下次登录"
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let saveButton = NSButton(title: "保存", target: self, action: #selector(saveSettings))
        saveButton.bezelStyle = .rounded
        saveButton.keyEquivalent = "\r"
        saveButton.isEnabled = false
        saveButton.toolTip = "保存全部修改并生效"
        self.saveButton = saveButton
        let buttons = NSStackView(views: [quitButton, spacer, resetButton, saveButton])
        buttons.orientation = .horizontal
        buttons.alignment = .centerY
        root.addArrangedSubview(buttons)
        buttons.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true

        content.addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: Self.contentInset),
            root.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -Self.contentInset),
            root.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
        ])

        content.layoutSubtreeIfNeeded()
        let height = ceil(root.fittingSize.height) + 40
        window?.setContentSize(NSSize(width: Self.contentWidth, height: height))
        window?.center()
        updateToastControlsEnabled()

        let notice = SaveNoticeView()
        content.addSubview(notice)
        NSLayoutConstraint.activate([
            notice.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            notice.centerYAnchor.constraint(equalTo: content.centerYAnchor),
        ])
        self.saveNoticeView = notice
    }

    private func makeTabContainer(sections: [NSView], width: CGFloat, fillHeight: Bool = false) -> (container: NSView, stack: NSStackView) {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 600))
        let stack = NSStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        if fillHeight {
            stack.distribution = .fill
        }
        for (index, section) in sections.enumerated() {
            if index > 0 {
                let sep = NSBox()
                sep.boxType = .separator
                stack.addArrangedSubview(sep)
                sep.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            }
            stack.addArrangedSubview(section)
            section.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        container.addSubview(stack)
        let bottomConstraint = fillHeight
            ? stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -2)
            : stack.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 4),
            bottomConstraint,
        ])
        container.layoutSubtreeIfNeeded()
        return (container, stack)
    }

    private func makeIndentedHint(_ text: String, maxWidth: CGFloat) -> NSStackView {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        label.preferredMaxLayoutWidth = maxWidth
        let row = NSStackView(views: [indentSpacer(), label])
        row.orientation = .horizontal
        row.alignment = .top
        row.spacing = 6
        return row
    }

    @objc private func switchTab(_ sender: NSSegmentedControl) {
        window?.makeFirstResponder(nil)
        if hasAnyRecording() {
            stopRecordingAndReapplyHotKeys()
        }
        tabView?.selectTabViewItem(at: sender.selectedSegment)
    }

    private func makeCustomAppsSection(innerWidth: CGFloat) -> NSStackView {
        let titleLabel = NSTextField(labelWithString: "自定义应用快捷键")
        titleLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        titleLabel.textColor = .secondaryLabelColor

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let addButton = NSButton(title: "+ 添加应用…", target: self, action: #selector(addCustomApp))
        addButton.bezelStyle = .rounded
        addButton.controlSize = .small
        addButton.toolTip = "选择系统中的任意应用程序并为其配置全局快捷键"

        let titleRow = NSStackView(views: [titleLabel, spacer, addButton])
        titleRow.orientation = .horizontal
        titleRow.alignment = .centerY

        let appHeader = headerLabel("应用")
        appHeader.widthAnchor.constraint(equalToConstant: 170).isActive = true
        let shortcutHeader = headerLabel("快捷键")
        shortcutHeader.widthAnchor.constraint(equalToConstant: 150).isActive = true
        let headerSpacer = NSView()
        headerSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let enabledHeader = headerLabel("启用")
        enabledHeader.alignment = .center
        enabledHeader.widthAnchor.constraint(equalToConstant: 36).isActive = true
        let deleteHeader = NSView()
        deleteHeader.translatesAutoresizingMaskIntoConstraints = false
        deleteHeader.widthAnchor.constraint(equalToConstant: 24).isActive = true
        deleteHeader.heightAnchor.constraint(equalToConstant: 1).isActive = true
        let scrollerInsetHeader = NSView()
        scrollerInsetHeader.translatesAutoresizingMaskIntoConstraints = false
        scrollerInsetHeader.widthAnchor.constraint(equalToConstant: 16).isActive = true
        scrollerInsetHeader.heightAnchor.constraint(equalToConstant: 1).isActive = true

        let headerRow = NSStackView(views: [appHeader, shortcutHeader, headerSpacer, enabledHeader, deleteHeader, scrollerInsetHeader])
        headerRow.orientation = .horizontal
        headerRow.alignment = .centerY
        headerRow.spacing = 10
        headerRow.setCustomSpacing(0, after: deleteHeader)

        let scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true

        let docView = FlippedView()
        docView.translatesAutoresizingMaskIntoConstraints = false

        let listStack = NSStackView()
        listStack.translatesAutoresizingMaskIntoConstraints = false
        listStack.orientation = .vertical
        listStack.alignment = .leading
        listStack.spacing = 8
        docView.addSubview(listStack)
        self.customAppsListStack = listStack

        NSLayoutConstraint.activate([
            listStack.leadingAnchor.constraint(equalTo: docView.leadingAnchor),
            listStack.trailingAnchor.constraint(equalTo: docView.trailingAnchor, constant: -16),
            listStack.topAnchor.constraint(equalTo: docView.topAnchor),
            listStack.bottomAnchor.constraint(equalTo: docView.bottomAnchor),
        ])

        scrollView.documentView = docView
        docView.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor).isActive = true
        scrollView.setContentHuggingPriority(.defaultLow, for: .vertical)
        scrollView.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        scrollView.heightAnchor.constraint(greaterThanOrEqualToConstant: 185).isActive = true

        let emptyLabel = NSTextField(labelWithString: "还没有添加其他应用，点击右上角“+ 添加应用…”选择任意软件。")
        emptyLabel.font = .systemFont(ofSize: 12)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        self.customAppsEmptyLabel = emptyLabel

        let hint = NSTextField(wrappingLabelWithString:
            "支持系统及第三方应用，快捷键全局生效；添加、删除或修改后需点击“保存”生效。")
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        hint.preferredMaxLayoutWidth = innerWidth

        let section = NSStackView(views: [titleRow, headerRow, scrollView, hint])
        section.orientation = .vertical
        section.alignment = .leading
        section.distribution = .fill
        section.spacing = 8
        titleRow.setContentHuggingPriority(.defaultHigh, for: .vertical)
        headerRow.setContentHuggingPriority(.defaultHigh, for: .vertical)
        hint.setContentHuggingPriority(.defaultHigh, for: .vertical)
        for subview in [titleRow, headerRow, scrollView, hint] {
            subview.widthAnchor.constraint(equalTo: section.widthAnchor).isActive = true
        }

        rebuildCustomAppsList()
        return section
    }

    private func makeBuiltInSystemSettingsRow() -> NSStackView {
        let id: HotKeyID = .openSystemSettings
        let icon: NSImage
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.systempreferences") {
            icon = NSWorkspace.shared.icon(forFile: appURL.path)
        } else {
            icon = NSImage(systemSymbolName: "gearshape", accessibilityDescription: "系统设置") ?? NSImage()
        }
        icon.size = NSSize(width: 18, height: 18)
        let iconView = NSImageView(image: icon)
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: 18).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 18).isActive = true

        let nameLabel = NSTextField(labelWithString: id.title)
        nameLabel.font = .systemFont(ofSize: 13)
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.toolTip = "内置功能，不可删除"
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let appBox = NSStackView(views: [iconView, nameLabel])
        appBox.orientation = .horizontal
        appBox.alignment = .centerY
        appBox.spacing = 6
        appBox.widthAnchor.constraint(equalToConstant: 170).isActive = true

        let recorder = ShortcutRecorderView(keyCode: HotKeySettings.keyCode(id),
                                            modifiers: HotKeySettings.modifiers(id))
        recorder.isFunctionEnabled = HotKeySettings.isEnabled(id)
        recorder.toolTip = "点击后按下打开系统设置的快捷键"
        recorder.onBeginRecording = {
            unregisterHotKeys()
        }
        recorder.onCommit = { [weak self] keyCode, modifiers in
            self?.commitShortcut(for: id, keyCode: keyCode, modifiers: modifiers) ?? false
        }
        recorder.onCancel = {
            _ = applyHotKeys()
        }
        recorder.widthAnchor.constraint(equalToConstant: 150).isActive = true
        recorder.heightAnchor.constraint(equalToConstant: 26).isActive = true

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let toggle = NSSwitch()
        toggle.controlSize = .small
        toggle.target = self
        toggle.action = #selector(toggleEnabled(_:))
        toggle.tag = Int(id.rawValue)
        toggle.state = HotKeySettings.isEnabled(id) ? .on : .off
        toggle.toolTip = "启用或停用“\(id.title)”"
        toggle.setAccessibilityLabel("启用\(id.title)")

        let deletePlaceholder = NSView()
        deletePlaceholder.translatesAutoresizingMaskIntoConstraints = false
        deletePlaceholder.widthAnchor.constraint(equalToConstant: 24).isActive = true
        deletePlaceholder.heightAnchor.constraint(equalToConstant: 24).isActive = true

        recorders[id] = recorder
        checkboxes[id] = toggle

        let row = NSStackView(views: [appBox, recorder, spacer, toggle, deletePlaceholder])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 10
        return row
    }

    private func rebuildCustomAppsList() {
        guard let listStack = customAppsListStack else { return }
        for recorder in customRecorders.values {
            recorder.endRecording()
        }
        customRecorders.removeAll()
        for subview in listStack.arrangedSubviews {
            listStack.removeArrangedSubview(subview)
            subview.removeFromSuperview()
        }

        let systemRow = builtInSystemSettingsRow ?? makeBuiltInSystemSettingsRow()
        builtInSystemSettingsRow = systemRow
        listStack.addArrangedSubview(systemRow)
        systemRow.widthAnchor.constraint(equalTo: listStack.widthAnchor).isActive = true

        if pendingCustomApps.isEmpty {
            if let emptyLabel = customAppsEmptyLabel {
                emptyLabel.isHidden = false
                listStack.setCustomSpacing(24, after: systemRow)
                listStack.addArrangedSubview(emptyLabel)
                emptyLabel.widthAnchor.constraint(equalTo: listStack.widthAnchor).isActive = true
            }
        } else {
            listStack.setCustomSpacing(8, after: systemRow)
            customAppsEmptyLabel?.isHidden = true
            for (index, item) in pendingCustomApps.enumerated() {
                let row = makeCustomAppRow(for: item, index: index)
                listStack.addArrangedSubview(row)
                row.widthAnchor.constraint(equalTo: listStack.widthAnchor).isActive = true
            }
        }
    }

    private func makeCustomAppRow(for item: CustomAppHotKey, index: Int) -> NSStackView {
        let icon = NSWorkspace.shared.icon(forFile: item.appPath)
        icon.size = NSSize(width: 18, height: 18)
        let iconView = NSImageView(image: icon)
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: 18).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 18).isActive = true

        let nameLabel = NSTextField(labelWithString: item.appName)
        nameLabel.font = .systemFont(ofSize: 13)
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.toolTip = item.appPath
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let appBox = NSStackView(views: [iconView, nameLabel])
        appBox.orientation = .horizontal
        appBox.alignment = .centerY
        appBox.spacing = 6
        appBox.widthAnchor.constraint(equalToConstant: 170).isActive = true

        let recorder = ShortcutRecorderView(keyCode: item.keyCode ?? 0,
                                            modifiers: item.modifiers ?? 0)
        recorder.hasShortcut = (item.keyCode != nil && item.modifiers != nil)
        recorder.isFunctionEnabled = item.isEnabled
        recorder.toolTip = "点击后按下打开“\(item.appName)”的快捷键"
        let itemID = item.id
        recorder.onBeginRecording = {
            unregisterHotKeys()
        }
        recorder.onCommit = { [weak self] keyCode, modifiers in
            self?.commitCustomShortcut(for: itemID, keyCode: keyCode, modifiers: modifiers) ?? false
        }
        recorder.onCancel = {
            _ = applyHotKeys()
        }
        recorder.widthAnchor.constraint(equalToConstant: 150).isActive = true
        recorder.heightAnchor.constraint(equalToConstant: 26).isActive = true
        customRecorders[item.id] = recorder

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let toggle = NSSwitch()
        toggle.controlSize = .small
        toggle.target = self
        toggle.action = #selector(toggleCustomAppEnabled(_:))
        toggle.tag = index
        toggle.state = item.isEnabled ? .on : .off
        toggle.toolTip = "启用或停用“打开 \(item.appName)”"
        toggle.setAccessibilityLabel("启用打开\(item.appName)")

        let deleteButton: NSButton
        if let trashImage = NSImage(systemSymbolName: "trash", accessibilityDescription: "删除") {
            deleteButton = NSButton(image: trashImage, target: self, action: #selector(deleteCustomApp(_:)))
            deleteButton.contentTintColor = .secondaryLabelColor
        } else {
            deleteButton = NSButton(title: "×", target: self, action: #selector(deleteCustomApp(_:)))
        }
        deleteButton.isBordered = false
        deleteButton.tag = index
        deleteButton.toolTip = "删除“\(item.appName)”"
        deleteButton.translatesAutoresizingMaskIntoConstraints = false
        deleteButton.widthAnchor.constraint(equalToConstant: 24).isActive = true
        deleteButton.heightAnchor.constraint(equalToConstant: 24).isActive = true

        let row = NSStackView(views: [appBox, recorder, spacer, toggle, deleteButton])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 10
        return row
    }

    @objc private func addCustomApp() {
        if hasAnyRecording() {
            stopRecordingAndReapplyHotKeys()
        }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "添加"
        panel.message = "选择要配置快捷键的应用程序"

        let handleURL: (URL) -> Void = { [weak self] url in
            guard let self = self else { return }
            let path = url.path
            if self.pendingCustomApps.contains(where: { $0.appPath == path }) {
                let alert = NSAlert()
                alert.messageText = "该应用已在列表中"
                alert.informativeText = "“\(FileManager.default.displayName(atPath: path))”已经添加过了，可以直接修改它的快捷键。"
                self.show(alert)
                return
            }
            let appName = FileManager.default.displayName(atPath: path)
            let bundleID = Bundle(url: url)?.bundleIdentifier
            let item = CustomAppHotKey(id: UUID().uuidString,
                                       appName: appName,
                                       appPath: path,
                                       bundleIdentifier: bundleID,
                                       keyCode: nil,
                                       modifiers: nil,
                                       isEnabled: true)
            self.pendingCustomApps.append(item)
            self.rebuildCustomAppsList()
            self.markChanged()
        }

        if let window = window, window.isVisible {
            panel.beginSheetModal(for: window) { response in
                guard response == .OK, let url = panel.url else { return }
                handleURL(url)
            }
        } else if panel.runModal() == .OK, let url = panel.url {
            handleURL(url)
        }
    }

    @objc private func toggleCustomAppEnabled(_ sender: NSSwitch) {
        let index = sender.tag
        guard pendingCustomApps.indices.contains(index) else { return }
        endAllRecordings()
        let enabled = sender.state == .on
        pendingCustomApps[index].isEnabled = enabled
        customRecorders[pendingCustomApps[index].id]?.isFunctionEnabled = enabled
        _ = applyHotKeys()
        markChanged()
    }

    @objc private func deleteCustomApp(_ sender: NSButton) {
        let index = sender.tag
        guard pendingCustomApps.indices.contains(index) else { return }
        if hasAnyRecording() {
            stopRecordingAndReapplyHotKeys()
        }
        pendingCustomApps.remove(at: index)
        rebuildCustomAppsList()
        markChanged()
    }

    private func makeRadialLauncherSection(innerWidth: CGFloat) -> NSStackView {
        let shortcutHeader = makeHeaderRow()
        let hotKeyRow = makeRow(for: .radialLauncher)
        hotKeyRow.heightAnchor.constraint(equalToConstant: 26).isActive = true

        let modeTitle = NSTextField(labelWithString: "触发方式")
        modeTitle.font = .systemFont(ofSize: 13)
        modeTitle.widthAnchor.constraint(equalToConstant: 170).isActive = true

        let modePopup = NSPopUpButton(frame: .zero, pullsDown: false)
        for mode in RadialTriggerMode.allCases {
            modePopup.addItem(withTitle: mode.title)
            modePopup.lastItem?.representedObject = mode.rawValue
        }
        selectRadialTriggerMode(AppSettings.radialTriggerMode, in: modePopup)
        modePopup.target = self
        modePopup.action = #selector(changeRadialTriggerMode(_:))
        modePopup.toolTip = "选择按下快捷键时圆盘的打开与收起方式"
        modePopup.widthAnchor.constraint(equalToConstant: 210).isActive = true
        self.radialTriggerModePopup = modePopup

        let modeRow = NSStackView(views: [modeTitle, modePopup, trailingSpacer()])
        modeRow.orientation = .horizontal
        modeRow.alignment = .centerY
        modeRow.spacing = 12
        modeRow.heightAnchor.constraint(equalToConstant: 24).isActive = true

        let launchOnReleaseSpacer = NSView()
        launchOnReleaseSpacer.translatesAutoresizingMaskIntoConstraints = false
        launchOnReleaseSpacer.widthAnchor.constraint(equalToConstant: 170).isActive = true
        launchOnReleaseSpacer.heightAnchor.constraint(equalToConstant: 1).isActive = true

        let launchOnReleaseCheckbox = NSButton(
            checkboxWithTitle: "松开按键直接打开指向的应用",
            target: self,
            action: #selector(toggleRadialLaunchOnRelease(_:))
        )
        launchOnReleaseCheckbox.state = AppSettings.radialLaunchOnRelease ? .on : .off
        launchOnReleaseCheckbox.toolTip = "仅在“按住打开，松开收起”模式下生效：开启后，鼠标移到图标上无需点击，直接松开快捷键即可打开该应用；关闭时松开仅收起圆盘"
        launchOnReleaseCheckbox.setContentCompressionResistancePriority(.required, for: .vertical)
        self.radialLaunchOnReleaseCheckbox = launchOnReleaseCheckbox
        updateRadialTriggerControlsEnabled()

        let launchOnReleaseRow = NSStackView(views: [launchOnReleaseSpacer, launchOnReleaseCheckbox, trailingSpacer()])
        launchOnReleaseRow.orientation = .horizontal
        launchOnReleaseRow.alignment = .centerY
        launchOnReleaseRow.spacing = 12
        launchOnReleaseRow.heightAnchor.constraint(equalToConstant: 20).isActive = true

        let positionTitle = NSTextField(labelWithString: "弹出位置")
        positionTitle.font = .systemFont(ofSize: 13)
        positionTitle.widthAnchor.constraint(equalToConstant: 170).isActive = true

        let positionPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        for mode in RadialPositionMode.allCases {
            positionPopup.addItem(withTitle: mode.title)
            positionPopup.lastItem?.representedObject = mode.rawValue
        }
        selectRadialPositionMode(AppSettings.radialPositionMode, in: positionPopup)
        positionPopup.target = self
        positionPopup.action = #selector(changeRadialPositionMode(_:))
        positionPopup.toolTip = "选择圆盘弹出时的中心位置"
        positionPopup.widthAnchor.constraint(equalToConstant: 210).isActive = true
        self.radialPositionModePopup = positionPopup

        let positionRow = NSStackView(views: [positionTitle, positionPopup, trailingSpacer()])
        positionRow.orientation = .horizontal
        positionRow.alignment = .centerY
        positionRow.spacing = 12
        positionRow.heightAnchor.constraint(equalToConstant: 24).isActive = true

        let holdDelayTitle = NSTextField(labelWithString: "长按触发时间")
        holdDelayTitle.font = .systemFont(ofSize: 13)
        holdDelayTitle.widthAnchor.constraint(equalToConstant: 170).isActive = true

        let holdDelayField = makeHoldDelayField(milliseconds: AppSettings.radialHoldDelayMilliseconds)
        holdDelayField.toolTip = "单修饰键在“按住打开”模式下，按住多久后弹出圆盘（0–2000 毫秒）"
        self.radialHoldDelayField = holdDelayField

        let holdDelayRow = NSStackView(views: [
            holdDelayTitle,
            holdDelayField,
            unitLabel("毫秒"),
            trailingSpacer(),
        ])
        holdDelayRow.orientation = .horizontal
        holdDelayRow.alignment = .centerY
        holdDelayRow.spacing = 8
        holdDelayRow.setCustomSpacing(12, after: holdDelayTitle)
        holdDelayRow.heightAnchor.constraint(equalToConstant: 24).isActive = true

        let bgColorTitle = NSTextField(labelWithString: "圆盘底色")
        bgColorTitle.font = .systemFont(ofSize: 13)
        bgColorTitle.widthAnchor.constraint(equalToConstant: 170).isActive = true

        let bgColorWell = makeColorWell(color: AppSettings.radialBackgroundColor,
                                        action: #selector(radialBackgroundColorChanged(_:)),
                                        toolTip: "应用圆盘的磨砂底色，支持透明度")
        self.radialBackgroundWell = bgColorWell

        let bgColorRow = NSStackView(views: [bgColorTitle, bgColorWell, trailingSpacer()])
        bgColorRow.orientation = .horizontal
        bgColorRow.alignment = .centerY
        bgColorRow.spacing = 12
        bgColorRow.heightAnchor.constraint(equalToConstant: 24).isActive = true

        let divider = NSBox()
        divider.boxType = .separator

        let listTitle = NSTextField(labelWithString: "圆盘应用（按顺时针排列）")
        listTitle.font = .systemFont(ofSize: 11, weight: .semibold)
        listTitle.textColor = .secondaryLabelColor

        let addButton = NSButton(title: "+ 添加应用…", target: self, action: #selector(addRadialApp))
        addButton.bezelStyle = .rounded
        addButton.controlSize = .small
        addButton.toolTip = "选择一个或多个应用程序添加到圆盘"

        let titleRow = NSStackView(views: [listTitle, trailingSpacer(), addButton])
        titleRow.orientation = .horizontal
        titleRow.alignment = .centerY

        let scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true

        let docView = FlippedView()
        docView.translatesAutoresizingMaskIntoConstraints = false

        let listStack = NSStackView()
        listStack.translatesAutoresizingMaskIntoConstraints = false
        listStack.orientation = .vertical
        listStack.alignment = .leading
        listStack.spacing = 6
        docView.addSubview(listStack)
        self.radialAppsListStack = listStack

        NSLayoutConstraint.activate([
            listStack.leadingAnchor.constraint(equalTo: docView.leadingAnchor),
            listStack.trailingAnchor.constraint(equalTo: docView.trailingAnchor, constant: -16),
            listStack.topAnchor.constraint(equalTo: docView.topAnchor),
            listStack.bottomAnchor.constraint(equalTo: docView.bottomAnchor),
        ])

        scrollView.documentView = docView
        docView.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor).isActive = true
        scrollView.setContentHuggingPriority(.defaultLow, for: .vertical)
        scrollView.setContentCompressionResistancePriority(.defaultLow, for: .vertical)

        let emptyLabel = NSTextField(labelWithString: "圆盘暂无应用，点击右上角“+ 添加应用…”选择软件。")
        emptyLabel.font = .systemFont(ofSize: 12)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        self.radialAppsEmptyLabel = emptyLabel

        let hint = NSTextField(wrappingLabelWithString:
            "仅应用圆盘支持单修饰键（如 ⌥ / ⌘）触发；修改后需点击“保存”生效。")
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        hint.preferredMaxLayoutWidth = innerWidth

        let section = NSStackView(views: [shortcutHeader, hotKeyRow, modeRow, launchOnReleaseRow, positionRow, holdDelayRow, bgColorRow, divider, titleRow, scrollView, hint])
        section.orientation = .vertical
        section.alignment = .leading
        section.distribution = .fill
        section.spacing = 8
        section.setCustomSpacing(8, after: modeRow)
        section.setCustomSpacing(8, after: launchOnReleaseRow)
        section.setCustomSpacing(8, after: positionRow)
        section.setCustomSpacing(8, after: holdDelayRow)
        section.setCustomSpacing(10, after: bgColorRow)
        section.setCustomSpacing(10, after: divider)

        for subview in [shortcutHeader, hotKeyRow, modeRow, launchOnReleaseRow, positionRow, holdDelayRow, bgColorRow, divider, titleRow, hint] {
            subview.setContentHuggingPriority(.defaultHigh, for: .vertical)
            subview.setContentCompressionResistancePriority(.required, for: .vertical)
        }
        for subview in [shortcutHeader, hotKeyRow, modeRow, launchOnReleaseRow, positionRow, holdDelayRow, bgColorRow, divider, titleRow, scrollView, hint] {
            subview.widthAnchor.constraint(equalTo: section.widthAnchor).isActive = true
        }

        rebuildRadialAppsList()
        return section
    }

    private func selectRadialTriggerMode(_ mode: RadialTriggerMode, in popup: NSPopUpButton?) {
        guard let popup = popup else { return }
        if let index = RadialTriggerMode.allCases.firstIndex(of: mode) {
            popup.selectItem(at: index)
        }
    }

    private func selectedRadialTriggerMode() -> RadialTriggerMode {
        guard let raw = radialTriggerModePopup?.selectedItem?.representedObject as? String,
              let mode = RadialTriggerMode(rawValue: raw) else {
            return .hold
        }
        return mode
    }

    private func selectRadialPositionMode(_ mode: RadialPositionMode, in popup: NSPopUpButton?) {
        guard let popup = popup else { return }
        if let index = RadialPositionMode.allCases.firstIndex(of: mode) {
            popup.selectItem(at: index)
        }
    }

    private func selectedRadialPositionMode() -> RadialPositionMode {
        guard let raw = radialPositionModePopup?.selectedItem?.representedObject as? String,
              let mode = RadialPositionMode(rawValue: raw) else {
            return .screenCenter
        }
        return mode
    }

    private func rebuildRadialAppsList() {
        guard let listStack = radialAppsListStack else { return }
        for subview in listStack.arrangedSubviews {
            listStack.removeArrangedSubview(subview)
            subview.removeFromSuperview()
        }

        if pendingRadialApps.isEmpty {
            if let emptyLabel = radialAppsEmptyLabel {
                emptyLabel.isHidden = false
                listStack.addArrangedSubview(emptyLabel)
                emptyLabel.widthAnchor.constraint(equalTo: listStack.widthAnchor).isActive = true
            }
        } else {
            radialAppsEmptyLabel?.isHidden = true
            for (index, item) in pendingRadialApps.enumerated() {
                let row = makeRadialAppRow(for: item, index: index, total: pendingRadialApps.count)
                listStack.addArrangedSubview(row)
                row.widthAnchor.constraint(equalTo: listStack.widthAnchor).isActive = true
            }
        }
    }

    private func makeRadialAppRow(for item: RadialAppItem, index: Int, total: Int) -> NSStackView {
        let indexLabel = NSTextField(labelWithString: "\(index + 1).")
        indexLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        indexLabel.textColor = .secondaryLabelColor
        indexLabel.alignment = .right
        indexLabel.widthAnchor.constraint(equalToConstant: 20).isActive = true

        let icon = NSWorkspace.shared.icon(forFile: item.appPath)
        icon.size = NSSize(width: 18, height: 18)
        let iconView = NSImageView(image: icon)
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: 18).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 18).isActive = true

        let nameLabel = NSTextField(labelWithString: item.appName)
        nameLabel.font = .systemFont(ofSize: 13)
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.toolTip = item.appPath
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let topButton = makeIconButton(symbolName: "arrow.up.to.line",
                                       fallback: "⤒",
                                       action: #selector(moveRadialAppToTop(_:)),
                                       tag: index,
                                       toolTip: "移至最前")
        topButton.isEnabled = index > 0

        let upButton = makeIconButton(symbolName: "chevron.up",
                                      fallback: "↑",
                                      action: #selector(moveRadialAppUp(_:)),
                                      tag: index,
                                      toolTip: "上移")
        upButton.isEnabled = index > 0

        let downButton = makeIconButton(symbolName: "chevron.down",
                                        fallback: "↓",
                                        action: #selector(moveRadialAppDown(_:)),
                                        tag: index,
                                        toolTip: "下移")
        downButton.isEnabled = index < total - 1

        let bottomButton = makeIconButton(symbolName: "arrow.down.to.line",
                                          fallback: "⤓",
                                          action: #selector(moveRadialAppToBottom(_:)),
                                          tag: index,
                                          toolTip: "移至最后")
        bottomButton.isEnabled = index < total - 1

        let deleteButton = makeIconButton(symbolName: "trash",
                                          fallback: "×",
                                          action: #selector(deleteRadialApp(_:)),
                                          tag: index,
                                          toolTip: "从圆盘移除“\(item.appName)”")

        let row = NSStackView(views: [indexLabel, iconView, nameLabel, trailingSpacer(), topButton, upButton, downButton, bottomButton, deleteButton])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 6
        return row
    }

    private func makeIconButton(symbolName: String,
                                fallback: String,
                                action: Selector,
                                tag: Int,
                                toolTip: String) -> NSButton {
        let button: NSButton
        if let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: toolTip) {
            button = NSButton(image: image, target: self, action: action)
            button.contentTintColor = .secondaryLabelColor
        } else {
            button = NSButton(title: fallback, target: self, action: action)
        }
        button.isBordered = false
        button.tag = tag
        button.toolTip = toolTip
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(equalToConstant: 22).isActive = true
        button.heightAnchor.constraint(equalToConstant: 22).isActive = true
        return button
    }

    @objc private func changeRadialTriggerMode(_ sender: NSPopUpButton) {
        updateRadialTriggerControlsEnabled()
        markChanged()
    }

    @objc private func changeRadialPositionMode(_ sender: NSPopUpButton) {
        markChanged()
    }

    @objc private func radialBackgroundColorChanged(_ sender: NSColorWell) {
        markChanged()
    }

    private func makeHoldDelayField(milliseconds: Int) -> NSTextField {
        let field = NSTextField(string: "\(milliseconds)")
        field.font = .systemFont(ofSize: 12)
        field.alignment = .right
        field.widthAnchor.constraint(equalToConstant: 52).isActive = true
        field.delegate = self

        let formatter = NumberFormatter()
        formatter.numberStyle = .none
        formatter.allowsFloats = false
        formatter.minimum = 0
        formatter.maximum = 2000
        field.formatter = formatter
        return field
    }

    private func committedHoldDelayMilliseconds(from field: NSTextField?, stored: Int) -> Int {
        guard let field = field else { return stored }
        let text = (field.currentEditor()?.string ?? field.stringValue)
            .trimmingCharacters(in: .whitespaces)
        guard let value = Int(text) else {
            field.integerValue = stored
            return stored
        }
        let clamped = min(2000, max(0, value))
        if clamped != value {
            field.integerValue = clamped
        }
        return clamped
    }

    @objc private func toggleRadialLaunchOnRelease(_ sender: NSButton) {
        markChanged()
    }

    private func updateRadialTriggerControlsEnabled() {
        radialTriggerModePopup?.isEnabled = true
        radialLaunchOnReleaseCheckbox?.isEnabled = (selectedRadialTriggerMode() == .hold)
    }

    @objc private func addRadialApp() {
        if hasAnyRecording() {
            stopRecordingAndReapplyHotKeys()
        }
        guard let window = window, window.isVisible else {
            openRadialAppFilePanel()
            return
        }
        let existingPaths = Set(pendingRadialApps.map { URL(fileURLWithPath: $0.appPath).standardizedFileURL.path })
        let picker = RadialAppPickerSheetController(
            existingPaths: existingPaths,
            onConfirm: { [weak self] chosen in
                guard let self = self else { return }
                self.radialAppPicker = nil
                var added = false
                for app in chosen {
                    if self.pendingRadialApps.contains(where: { $0.appPath == app.appPath }) {
                        continue
                    }
                    self.pendingRadialApps.append(RadialAppItem(
                        id: UUID().uuidString,
                        appName: app.appName,
                        appPath: app.appPath,
                        bundleIdentifier: app.bundleIdentifier
                    ))
                    added = true
                }
                if added {
                    self.rebuildRadialAppsList()
                    self.markChanged()
                }
            },
            onBrowseFiles: { [weak self] in
                guard let self = self else { return }
                self.radialAppPicker = nil
                DispatchQueue.main.async {
                    self.openRadialAppFilePanel()
                }
            }
        )
        self.radialAppPicker = picker
        picker.present(on: window)
    }

    private func openRadialAppFilePanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "添加"
        panel.message = "选择要添加到应用圆盘的应用程序（按住 ⌘ 或 ⇧ 可多选）"

        let handleURLs: ([URL]) -> Void = { [weak self] urls in
            guard let self = self else { return }
            var added = false
            for url in urls {
                let path = url.standardizedFileURL.path
                if self.pendingRadialApps.contains(where: { $0.appPath == path }) {
                    continue
                }
                let appName = FileManager.default.displayName(atPath: path)
                let bundleID = Bundle(url: url)?.bundleIdentifier
                let item = RadialAppItem(id: UUID().uuidString,
                                         appName: appName,
                                         appPath: path,
                                         bundleIdentifier: bundleID)
                self.pendingRadialApps.append(item)
                added = true
            }
            if added {
                self.rebuildRadialAppsList()
                self.markChanged()
            } else if urls.count == 1, let first = urls.first {
                let alert = NSAlert()
                alert.messageText = "该应用已在圆盘中"
                alert.informativeText = "“\(FileManager.default.displayName(atPath: first.path))”已经添加到应用圆盘了。"
                self.show(alert)
            }
        }

        if let window = window, window.isVisible {
            panel.beginSheetModal(for: window) { response in
                guard response == .OK, !panel.urls.isEmpty else { return }
                handleURLs(panel.urls)
            }
        } else if panel.runModal() == .OK, !panel.urls.isEmpty {
            handleURLs(panel.urls)
        }
    }

    @objc private func moveRadialAppToTop(_ sender: NSButton) {
        let index = sender.tag
        guard index > 0, pendingRadialApps.indices.contains(index) else { return }
        let item = pendingRadialApps.remove(at: index)
        pendingRadialApps.insert(item, at: 0)
        rebuildRadialAppsList()
        markChanged()
    }

    @objc private func moveRadialAppUp(_ sender: NSButton) {
        let index = sender.tag
        guard index > 0, pendingRadialApps.indices.contains(index) else { return }
        pendingRadialApps.swapAt(index, index - 1)
        rebuildRadialAppsList()
        markChanged()
    }

    @objc private func moveRadialAppDown(_ sender: NSButton) {
        let index = sender.tag
        guard index + 1 < pendingRadialApps.count, pendingRadialApps.indices.contains(index) else { return }
        pendingRadialApps.swapAt(index, index + 1)
        rebuildRadialAppsList()
        markChanged()
    }

    @objc private func moveRadialAppToBottom(_ sender: NSButton) {
        let index = sender.tag
        guard index + 1 < pendingRadialApps.count, pendingRadialApps.indices.contains(index) else { return }
        let item = pendingRadialApps.remove(at: index)
        pendingRadialApps.append(item)
        rebuildRadialAppsList()
        markChanged()
    }

    @objc private func deleteRadialApp(_ sender: NSButton) {
        let index = sender.tag
        guard pendingRadialApps.indices.contains(index) else { return }
        pendingRadialApps.remove(at: index)
        rebuildRadialAppsList()
        markChanged()
    }

    private func makeSection(_ title: String, rows: [NSView]) -> NSStackView {
        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        titleLabel.textColor = .secondaryLabelColor

        let body = NSStackView()
        body.orientation = .vertical
        body.alignment = .leading
        body.spacing = 10
        for row in rows {
            body.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true
        }

        let section = NSStackView(views: [titleLabel, body])
        section.orientation = .vertical
        section.alignment = .leading
        section.spacing = 7
        body.widthAnchor.constraint(equalTo: section.widthAnchor).isActive = true
        return section
    }

    private func makeHeaderRow() -> NSStackView {
        let feature = headerLabel("功能")
        feature.widthAnchor.constraint(equalToConstant: 170).isActive = true
        let shortcut = headerLabel("快捷键")
        shortcut.widthAnchor.constraint(equalToConstant: 170).isActive = true
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let enabled = headerLabel("启用")
        enabled.alignment = .center
        enabled.widthAnchor.constraint(equalToConstant: 36).isActive = true

        let row = NSStackView(views: [feature, shortcut, spacer, enabled])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 12
        return row
    }

    private func headerLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 11, weight: .semibold)
        label.textColor = .secondaryLabelColor
        return label
    }

    private func makeRow(for id: HotKeyID) -> NSStackView {
        let name = NSTextField(labelWithString: id.title)
        name.font = .systemFont(ofSize: 13)
        name.widthAnchor.constraint(equalToConstant: 170).isActive = true

        let recorder = ShortcutRecorderView(keyCode: HotKeySettings.keyCode(id),
                                            modifiers: HotKeySettings.modifiers(id))
        recorder.isFunctionEnabled = HotKeySettings.isEnabled(id)
        if id == .radialLauncher {
            recorder.allowsModifierOnly = true
            recorder.toolTip = "点击后按下组合键，或单按 ⌘ / ⌥ / ⌃ / ⇧ 作为长按触发键"
        } else {
            recorder.toolTip = "点击后按下新的快捷键"
        }
        recorder.onBeginRecording = {
            // Registered global hot keys swallow key events; release them so the
            // recorder can receive the combination being typed.
            unregisterHotKeys()
        }
        recorder.onCommit = { [weak self] keyCode, modifiers in
            self?.commitShortcut(for: id, keyCode: keyCode, modifiers: modifiers) ?? false
        }
        recorder.onCancel = {
            // Recording unregisters the hot keys; restore the saved ones.
            _ = applyHotKeys()
        }
        recorder.widthAnchor.constraint(equalToConstant: 170).isActive = true
        recorder.heightAnchor.constraint(equalToConstant: 26).isActive = true

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let toggle = NSSwitch()
        toggle.controlSize = .small
        toggle.target = self
        toggle.action = #selector(toggleEnabled(_:))
        toggle.tag = Int(id.rawValue)
        toggle.state = HotKeySettings.isEnabled(id) ? .on : .off
        toggle.toolTip = "启用或停用“\(id.title)”"
        toggle.setAccessibilityLabel("启用\(id.title)")

        recorders[id] = recorder
        checkboxes[id] = toggle

        let row = NSStackView(views: [name, recorder, spacer, toggle])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 12
        return row
    }

    /// Folder picker row shown under “打开访达”.
    private func makeFinderTargetRow() -> NSStackView {
        let caption = NSTextField(labelWithString: "打开位置")
        caption.font = .systemFont(ofSize: 11)
        caption.textColor = .secondaryLabelColor
        caption.widthAnchor.constraint(equalToConstant: 170).isActive = true

        let label = NSTextField(labelWithString: "")
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        finderTargetLabel = label
        updateFinderTargetLabel()

        let chooseButton = NSButton(title: "选择…", target: self, action: #selector(chooseFinderTarget))
        chooseButton.bezelStyle = .rounded
        chooseButton.controlSize = .small
        chooseButton.toolTip = "选择“打开访达”要打开的文件夹"

        let row = NSStackView(views: [caption, label, trailingSpacer(), chooseButton])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 12
        return row
    }

    /// Hold/fade timing for the trigger hint, in milliseconds.
    private func makeToastRow() -> NSStackView {
        let holdField = makeToastField(milliseconds: AppSettings.toastHoldMilliseconds)
        holdField.toolTip = "提示保持完全显示的时间；这段时间结束后开始淡出（0–5000 毫秒）"
        toastHoldField = holdField
        let fadeField = makeToastField(milliseconds: AppSettings.toastFadeMilliseconds)
        fadeField.toolTip = "从开始淡出到完全消失所用的时间（0–5000 毫秒）"
        toastFadeField = fadeField

        let row = NSStackView(views: [
            indentSpacer(),
            settingLabel("停留"),
            holdField,
            unitLabel("毫秒"),
            columnGap(),
            settingLabel("淡出"),
            fadeField,
            unitLabel("毫秒"),
            trailingSpacer(),
        ])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 6
        return row
    }

    private func unitLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        return label
    }

    private func settingLabel(_ text: String) -> NSTextField {
        let label = unitLabel(text)
        label.alignment = .right
        label.widthAnchor.constraint(equalToConstant: 30).isActive = true
        return label
    }

    private func indentSpacer() -> NSView {
        let view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.widthAnchor.constraint(equalToConstant: 19).isActive = true
        view.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return view
    }

    private func columnGap() -> NSView {
        let view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.widthAnchor.constraint(equalToConstant: 24).isActive = true
        view.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return view
    }

    /// Aligns the second color well with the fade field above it.
    private func colorColumnGap() -> NSView {
        let view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.widthAnchor.constraint(equalToConstant: 62).isActive = true
        view.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return view
    }

    private func trailingSpacer() -> NSView {
        let view = NSView()
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return view
    }

    /// Background and text colors for the trigger hint, edited with the system
    /// color picker.
    private func makeToastColorRow() -> NSStackView {
        let backgroundWell = makeColorWell(color: AppSettings.toastBackgroundColor,
                                           action: #selector(toastBackgroundColorChanged(_:)),
                                           toolTip: "触发提示的背景颜色，支持透明度")
        toastBackgroundWell = backgroundWell
        let textWell = makeColorWell(color: AppSettings.toastTextColor,
                                     action: #selector(toastTextColorChanged(_:)),
                                     toolTip: "触发提示的文字和快捷键颜色，支持透明度")
        toastTextWell = textWell

        let row = NSStackView(views: [
            indentSpacer(),
            settingLabel("背景"),
            backgroundWell,
            colorColumnGap(),
            settingLabel("文字"),
            textWell,
            trailingSpacer(),
        ])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 6
        return row
    }

    private func makeColorWell(color: NSColor, action: Selector, toolTip: String) -> NSColorWell {
        let well = NSColorWell()
        well.color = color
        well.target = self
        well.action = action
        well.isContinuous = true
        if #available(macOS 14.0, *) {
            well.supportsAlpha = true
        }
        NSColorPanel.shared.showsAlpha = true
        well.toolTip = toolTip
        well.translatesAutoresizingMaskIntoConstraints = false
        well.widthAnchor.constraint(equalToConstant: 44).isActive = true
        well.heightAnchor.constraint(equalToConstant: 24).isActive = true
        return well
    }

    private func makeToastField(milliseconds: Int) -> NSTextField {
        let field = NSTextField(string: "\(milliseconds)")
        field.font = .systemFont(ofSize: 12)
        field.alignment = .right
        field.widthAnchor.constraint(equalToConstant: 52).isActive = true
        field.delegate = self

        let formatter = NumberFormatter()
        formatter.numberStyle = .none
        formatter.allowsFloats = false
        formatter.minimum = 0
        formatter.maximum = 5000
        field.formatter = formatter
        return field
    }

    @objc private func toggleToast(_ sender: NSButton) {
        updateToastControlsEnabled()
        markChanged()
    }

    @objc private func toastBackgroundColorChanged(_ sender: NSColorWell) {
        markChanged()
    }

    @objc private func toastTextColorChanged(_ sender: NSColorWell) {
        markChanged()
    }

    private func updateToastControlsEnabled() {
        let enabled = toastCheckbox?.state == .on
        toastHoldField?.isEnabled = enabled
        toastFadeField?.isEnabled = enabled
        toastBackgroundWell?.isEnabled = enabled
        toastTextWell?.isEnabled = enabled
    }

    private func committedToastMilliseconds(from field: NSTextField?, stored: Int) -> Int {
        guard let field = field else { return stored }
        // The text may still live in the field editor if editing did not end.
        let text = (field.currentEditor()?.string ?? field.stringValue)
            .trimmingCharacters(in: .whitespaces)
        guard let value = Int(text) else {
            field.integerValue = stored
            return stored
        }
        let clamped = min(5000, max(0, value))
        if clamped != value {
            field.integerValue = clamped
        }
        return clamped
    }

    @objc private func chooseFinderTarget() {
        if hasAnyRecording() {
            stopRecordingAndReapplyHotKeys()
        }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.prompt = "选择"
        panel.message = "选择“打开访达”快捷键要打开的文件夹"
        panel.directoryURL = URL(fileURLWithPath: pendingFinderPath ?? NSHomeDirectory())

        if let window = window, window.isVisible {
            panel.beginSheetModal(for: window) { [weak self] response in
                guard response == .OK, let url = panel.url else { return }
                self?.stageFinderPath(url.path)
            }
        } else if panel.runModal() == .OK, let url = panel.url {
            stageFinderPath(url.path)
        }
    }

    private func stageFinderPath(_ path: String) {
        pendingFinderPath = path
        updateFinderTargetLabel()
        markChanged()
    }

    private func updateFinderTargetLabel() {
        let path = pendingFinderPath ?? NSHomeDirectory()
        let abbreviated = (path as NSString).abbreviatingWithTildeInPath
        finderTargetLabel?.stringValue = pendingFinderPath == nil ? "主目录（\(abbreviated)）" : abbreviated
        finderTargetLabel?.toolTip = path
    }

    @objc private func toggleEnabled(_ sender: NSSwitch) {
        guard let id = HotKeyID(rawValue: UInt32(sender.tag)) else { return }
        // Leave recording mode before the enabled state changes.
        endAllRecordings()
        recorders[id]?.isFunctionEnabled = sender.state == .on
        // endRecording does not restore the global hot keys by itself.
        _ = applyHotKeys()
        markChanged()
    }

    private func findShortcutConflict(excludingBuiltIn: HotKeyID? = nil,
                                      excludingCustomID: String? = nil,
                                      keyCode: UInt32,
                                      modifiers: UInt32) -> (title: String, isEnabled: Bool)? {
        for other in HotKeyID.allCases where other != excludingBuiltIn {
            guard let recorder = recorders[other] else { continue }
            if recorder.keyCode == keyCode && recorder.modifiers == modifiers {
                return (other.title, checkboxes[other]?.state == .on)
            }
        }
        for item in pendingCustomApps where item.id != excludingCustomID {
            guard let kc = item.keyCode, let mods = item.modifiers else { continue }
            if kc == keyCode && mods == modifiers {
                return ("打开 \(item.appName)", item.isEnabled)
            }
        }
        return nil
    }

    private func commitShortcut(for id: HotKeyID, keyCode: UInt32, modifiers: UInt32) -> Bool {
        if let conflict = findShortcutConflict(excludingBuiltIn: id, keyCode: keyCode, modifiers: modifiers) {
            let alert = NSAlert()
            alert.messageText = "快捷键冲突"
            var detail = "“\(conflict.title)”已经使用了 \(shortcutDescription(keyCode: keyCode, modifiers: modifiers))。"
            if !conflict.isEnabled {
                detail += "该功能当前未启用，启用后会产生冲突。"
            }
            alert.informativeText = detail + "请换一个组合键。"
            show(alert)
            return false
        }
        // Recording unregisters the hot keys; keep the saved ones working until
        // the user clicks 保存.
        _ = applyHotKeys()
        markChanged()
        return true
    }

    private func commitCustomShortcut(for itemID: String, keyCode: UInt32, modifiers: UInt32) -> Bool {
        if let conflict = findShortcutConflict(excludingCustomID: itemID, keyCode: keyCode, modifiers: modifiers) {
            let alert = NSAlert()
            alert.messageText = "快捷键冲突"
            var detail = "“\(conflict.title)”已经使用了 \(shortcutDescription(keyCode: keyCode, modifiers: modifiers))。"
            if !conflict.isEnabled {
                detail += "该功能当前未启用，启用后会产生冲突。"
            }
            alert.informativeText = detail + "请换一个组合键。"
            show(alert)
            return false
        }
        if let idx = pendingCustomApps.firstIndex(where: { $0.id == itemID }) {
            pendingCustomApps[idx].keyCode = keyCode
            pendingCustomApps[idx].modifiers = modifiers
        }
        _ = applyHotKeys()
        markChanged()
        return true
    }

    func reportRegistrationFailures(_ failures: [String]) {
        guard !failures.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = "部分快捷键未能注册"
        alert.informativeText = "以下快捷键可能已被其他应用占用：\(failures.joined(separator: "、"))。请换一个组合键，或取消勾选该功能。"
        show(alert)
    }

    private func show(_ alert: NSAlert) {
        if let window = window, window.isVisible {
            alert.beginSheetModal(for: window, completionHandler: nil)
        } else {
            alert.runModal()
        }
    }

    @objc private func resetDefaults() {
        // Stage the defaults; they are applied only after clicking 保存.
        endAllRecordings()
        for id in HotKeyID.allCases {
            recorders[id]?.isFunctionEnabled = id.defaultEnabled
            recorders[id]?.keyCode = id.defaultKeyCode
            recorders[id]?.modifiers = id.defaultModifiers
            checkboxes[id]?.state = id.defaultEnabled ? .on : .off
        }
        window?.makeFirstResponder(nil)
        _ = applyHotKeys()
        toastHoldField?.integerValue = AppSettings.defaultToastHoldMilliseconds
        toastFadeField?.integerValue = AppSettings.defaultToastFadeMilliseconds
        toastCheckbox?.state = .on
        toastBackgroundWell?.color = AppSettings.defaultToastBackgroundColor
        toastTextWell?.color = AppSettings.defaultToastTextColor
        unminimizeCheckbox?.state = .on
        selectRadialTriggerMode(.hold, in: radialTriggerModePopup)
        selectRadialPositionMode(.screenCenter, in: radialPositionModePopup)
        radialLaunchOnReleaseCheckbox?.state = .off
        radialHoldDelayField?.integerValue = AppSettings.defaultRadialHoldDelayMilliseconds
        radialBackgroundWell?.color = AppSettings.defaultRadialBackgroundColor
        updateRadialTriggerControlsEnabled()
        updateToastControlsEnabled()
        markChanged()
    }

    @objc private func saveSettings() {
        guard hasUnsavedChanges else { return }
        // Commit the field editor first so a freshly typed timing counts.
        window?.makeFirstResponder(nil)
        endAllRecordings()

        let hold = committedToastMilliseconds(from: toastHoldField, stored: AppSettings.toastHoldMilliseconds)
        let fade = committedToastMilliseconds(from: toastFadeField, stored: AppSettings.toastFadeMilliseconds)
        let radialHoldDelay = committedHoldDelayMilliseconds(from: radialHoldDelayField,
                                                             stored: AppSettings.radialHoldDelayMilliseconds)

        if let conflict = stagedShortcutConflict() {
            let alert = NSAlert()
            alert.messageText = "快捷键冲突"
            alert.informativeText = "“\(conflict.firstTitle)”和“\(conflict.secondTitle)”都使用了 "
                + "\(shortcutDescription(keyCode: conflict.keyCode, modifiers: conflict.modifiers))。"
                + "请先修改其中一个，再点击保存。"
            show(alert)
            return
        }

        for id in HotKeyID.allCases {
            HotKeySettings.setEnabled(checkboxes[id]?.state == .on, for: id)
            if let recorder = recorders[id] {
                HotKeySettings.setShortcut(keyCode: recorder.keyCode,
                                           modifiers: recorder.modifiers,
                                           for: id)
            }
        }
        CustomAppHotKeyStore.save(pendingCustomApps)
        RadialAppStore.save(pendingRadialApps)
        AppSettings.setRadialTriggerMode(selectedRadialTriggerMode())
        AppSettings.setRadialPositionMode(selectedRadialPositionMode())
        AppSettings.setRadialLaunchOnRelease(radialLaunchOnReleaseCheckbox?.state == .on)
        AppSettings.setRadialHoldDelayMilliseconds(radialHoldDelay)
        if let color = radialBackgroundWell?.color {
            AppSettings.setRadialBackgroundColor(color)
        }
        AppSettings.setShowsToast(toastCheckbox?.state == .on)
        AppSettings.setToastHoldMilliseconds(hold)
        AppSettings.setToastFadeMilliseconds(fade)
        if let color = toastBackgroundWell?.color {
            AppSettings.setToastBackgroundColor(color)
        }
        if let color = toastTextWell?.color {
            AppSettings.setToastTextColor(color)
        }
        let showsIcon = statusIconCheckbox.map { $0.state == .on } ?? AppSettings.showsStatusBarIcon
        AppSettings.setShowsStatusBarIcon(showsIcon)
        AppSettings.setUnminimizeActivatedApp(unminimizeCheckbox?.state == .on)
        if let path = pendingFinderPath {
            AppSettings.setFinderPath(path)
        }

        statusBarController?.setVisible(showsIcon)
        toastController.refreshAppearance()
        let failures = applyHotKeys()
        reloadFromSaved()
        if failures.isEmpty {
            showSaveNotice()
        } else {
            reportRegistrationFailures(failures)
        }
    }

    private func showSaveNotice() {
        guard let notice = saveNoticeView else { return }
        saveNoticeHideWorkItem?.cancel()
        saveNoticeGeneration += 1
        let generation = saveNoticeGeneration

        notice.layer?.removeAllAnimations()
        notice.isHidden = false
        notice.alphaValue = 0

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            notice.animator().alphaValue = 1
        }

        let work = DispatchWorkItem { [weak self, weak notice] in
            guard let self = self,
                  let notice = notice,
                  self.saveNoticeGeneration == generation else { return }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.25
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                notice.animator().alphaValue = 0
            }, completionHandler: { [weak self, weak notice] in
                guard let self = self,
                      let notice = notice,
                      self.saveNoticeGeneration == generation else { return }
                notice.isHidden = true
            })
        }
        saveNoticeHideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1, execute: work)
    }

    private func hideSaveNoticeImmediately() {
        saveNoticeHideWorkItem?.cancel()
        saveNoticeHideWorkItem = nil
        saveNoticeGeneration += 1
        saveNoticeView?.layer?.removeAllAnimations()
        saveNoticeView?.isHidden = true
        saveNoticeView?.alphaValue = 0
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    @objc private func toggleStatusBarIcon(_ sender: NSButton) {
        markChanged()
    }

    @objc private func toggleUnminimizeOnActivate(_ sender: NSButton) {
        markChanged()
    }

    private func markChanged() {
        hasUnsavedChanges = true
    }

    private func stagedShortcutConflict() -> (firstTitle: String, secondTitle: String, keyCode: UInt32, modifiers: UInt32)? {
        var seen: [String: String] = [:]
        for id in HotKeyID.allCases where checkboxes[id]?.state == .on {
            guard let recorder = recorders[id] else { continue }
            let key = "\(recorder.keyCode)-\(recorder.modifiers)"
            if let first = seen[key] {
                return (first, id.title, recorder.keyCode, recorder.modifiers)
            }
            seen[key] = id.title
        }
        for item in pendingCustomApps where item.isEnabled {
            guard let keyCode = item.keyCode, let modifiers = item.modifiers else { continue }
            let key = "\(keyCode)-\(modifiers)"
            let title = "打开 \(item.appName)"
            if let first = seen[key] {
                return (first, title, keyCode, modifiers)
            }
            seen[key] = title
        }
        return nil
    }

    /// Restores every control from the persisted settings and forgets staged
    /// changes. Global hot keys stop working while a shortcut is being recorded,
    /// so re-register them if that was the case.
    private func reloadFromSaved() {
        let wasRecording = hasAnyRecording()
        endAllRecordings()
        for id in HotKeyID.allCases {
            recorders[id]?.isFunctionEnabled = HotKeySettings.isEnabled(id)
            recorders[id]?.keyCode = HotKeySettings.keyCode(id)
            recorders[id]?.modifiers = HotKeySettings.modifiers(id)
            checkboxes[id]?.state = HotKeySettings.isEnabled(id) ? .on : .off
        }
        pendingCustomApps = CustomAppHotKeyStore.load()
        rebuildCustomAppsList()
        pendingRadialApps = RadialAppStore.load()
        rebuildRadialAppsList()
        selectRadialTriggerMode(AppSettings.radialTriggerMode, in: radialTriggerModePopup)
        selectRadialPositionMode(AppSettings.radialPositionMode, in: radialPositionModePopup)
        radialLaunchOnReleaseCheckbox?.state = AppSettings.radialLaunchOnRelease ? .on : .off
        radialHoldDelayField?.integerValue = AppSettings.radialHoldDelayMilliseconds
        radialBackgroundWell?.color = AppSettings.radialBackgroundColor
        updateRadialTriggerControlsEnabled()
        pendingFinderPath = AppSettings.finderPath
        updateFinderTargetLabel()
        toastHoldField?.integerValue = AppSettings.toastHoldMilliseconds
        toastFadeField?.integerValue = AppSettings.toastFadeMilliseconds
        toastCheckbox?.state = AppSettings.showsToast ? .on : .off
        toastBackgroundWell?.color = AppSettings.toastBackgroundColor
        toastTextWell?.color = AppSettings.toastTextColor
        statusIconCheckbox?.state = AppSettings.showsStatusBarIcon ? .on : .off
        unminimizeCheckbox?.state = AppSettings.unminimizeActivatedApp ? .on : .off
        updateToastControlsEnabled()
        hasUnsavedChanges = false
        if wasRecording {
            _ = applyHotKeys()
        }
    }

    private func hasAnyRecording() -> Bool {
        recorders.values.contains { $0.isRecording } || customRecorders.values.contains { $0.isRecording }
    }

    private func endAllRecordings() {
        for recorder in recorders.values {
            recorder.endRecording()
        }
        for recorder in customRecorders.values {
            recorder.endRecording()
        }
    }

    private func stopRecordingAndReapplyHotKeys() {
        endAllRecordings()
        _ = applyHotKeys()
    }
}

private final class StatusBarController: NSObject {
    private let settingsController: SettingsWindowController
    private var statusItem: NSStatusItem?

    init(settingsController: SettingsWindowController) {
        self.settingsController = settingsController
        super.init()
        setVisible(AppSettings.showsStatusBarIcon)
    }

    /// Shows or removes the menu bar icon immediately.
    func setVisible(_ visible: Bool) {
        if visible {
            guard statusItem == nil else { return }
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            if let button = item.button {
                if let image = NSImage(systemSymbolName: "command", accessibilityDescription: "KeyPilot") {
                    image.isTemplate = true
                    button.image = image
                } else {
                    button.title = "⌘"
                }
                button.target = self
                button.action = #selector(handleClick(_:))
                button.sendAction(on: [.leftMouseUp, .rightMouseUp])
                button.toolTip = "KeyPilot：点击打开设置，右键查看更多"
            }
            statusItem = item
        } else {
            if let statusItem = statusItem {
                NSStatusBar.system.removeStatusItem(statusItem)
            }
            statusItem = nil
        }
    }

    @objc private func handleClick(_ sender: Any?) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showMenu()
        } else {
            settingsController.show()
        }
    }

    private func showMenu() {
        guard let statusItem = statusItem else { return }
        let menu = NSMenu()

        let settingsItem = NSMenuItem(title: "设置…", action: #selector(openSettings), keyEquivalent: "")
        settingsItem.target = self
        menu.addItem(settingsItem)
        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 KeyPilot", action: #selector(quit), keyEquivalent: "")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func openSettings() { settingsController.show() }
    @objc private func quit() { NSApp.terminate(nil) }
}

/// Small centered overlay that confirms a hot key fired. It never receives
/// mouse events and hides itself after the configured hold and fade times.
private final class ToastController {
    private let panel: NSPanel
    private let content: ToastContentView
    private var hideWorkItem: DispatchWorkItem?
    private var fadeGeneration = 0

    init() {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 156, height: 120),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered,
                            defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // A window shadow around transparent content shows up as a light rim.
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.ignoresMouseEvents = true
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        self.panel = panel

        let content = ToastContentView()
        content.autoresizingMask = [.width, .height]
        panel.contentView = content
        self.content = content
    }

    func show(_ id: HotKeyID) {
        show(keyCode: HotKeySettings.keyCode(id), modifiers: HotKeySettings.modifiers(id))
    }

    func show(keyCode: UInt32, modifiers: UInt32) {
        content.update(keyCode: keyCode,
                       modifiers: modifiers,
                       background: AppSettings.toastBackgroundColor,
                       text: AppSettings.toastTextColor)
        let size = content.preferredSize
        panel.setContentSize(size)

        // Center on the screen the user is working on (the one with the key
        // window); never follows the mouse, matching system-default behavior.
        if let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: (visible.midX - size.width / 2).rounded(),
                                         y: (visible.midY - size.height / 2).rounded()))
        }

        fadeGeneration += 1
        let generation = fadeGeneration
        hideWorkItem?.cancel()
        panel.contentView?.layer?.removeAllAnimations()
        panel.alphaValue = 1
        panel.orderFrontRegardless()

        let hold = AppSettings.toastHoldMilliseconds
        let fade = AppSettings.toastFadeMilliseconds
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            guard fade > 0 else {
                self.panel.orderOut(nil)
                return
            }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = Double(fade) / 1000
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                self.panel.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                guard let self = self, self.fadeGeneration == generation else { return }
                self.panel.orderOut(nil)
                self.panel.alphaValue = 1
            })
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(hold) / 1000, execute: work)
    }

    /// Applies newly chosen colors to a hint that is currently on screen.
    func refreshAppearance() {
        guard panel.isVisible else { return }
        content.applyColors(background: AppSettings.toastBackgroundColor,
                            text: AppSettings.toastTextColor)
    }
}

/// WeChat-style card showing only the shortcut that fired: solid dark gray,
/// large white type, generous corner radius. It draws its own background so the
/// panel has no frame or margin around it.
private final class ToastContentView: NSView {
    private static let shortcutFont = NSFont.systemFont(ofSize: 32, weight: .medium)
    private static let cornerRadius: CGFloat = 10
    private static let minimumWidth: CGFloat = 132
    private static let height: CGFloat = 120
    private static let horizontalPadding: CGFloat = 28

    private let shortcutLabel = NSTextField(labelWithString: "")
    private var shortcut = ""

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = Self.cornerRadius
        layer?.masksToBounds = true

        shortcutLabel.translatesAutoresizingMaskIntoConstraints = false
        shortcutLabel.alignment = .center
        shortcutLabel.maximumNumberOfLines = 1
        addSubview(shortcutLabel)

        NSLayoutConstraint.activate([
            shortcutLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            shortcutLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            shortcutLabel.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor,
                                                   constant: Self.horizontalPadding),
            shortcutLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor,
                                                    constant: -Self.horizontalPadding),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(keyCode: UInt32,
                modifiers: UInt32,
                background: NSColor,
                text: NSColor) {
        shortcut = shortcutHUDText(keyCode: keyCode, modifiers: modifiers)
        applyColors(background: background, text: text)
    }

    func applyColors(background: NSColor, text: NSColor) {
        layer?.backgroundColor = background.cgColor
        var attributes: [NSAttributedString.Key: Any] = [:]
        if let font = nonNilFont(Self.shortcutFont) ?? nonNilFont(NSFont.labelFont(ofSize: 32)) {
            attributes[.font] = font
        }
        if let foreground = nonNilColor(text) {
            attributes[.foregroundColor] = foreground
        }
        shortcutLabel.attributedStringValue = NSAttributedString(
            string: shortcut,
            attributes: attributes
        )
    }

    var preferredSize: NSSize {
        // Measure the text itself: the label may currently be squeezed by the
        // panel's previous, narrower size.
        let textSize = shortcutLabel.attributedStringValue.size()
        return NSSize(width: max(Self.minimumWidth,
                                 ceil(textSize.width) + Self.horizontalPadding * 2),
                      height: Self.height)
    }
}

// MARK: - Radial App Launcher

private final class RadialPalettePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private struct RadialLayout {
    let innerRadius: CGFloat
    let outerRadius: CGFloat
    let iconSize: CGFloat

    static func compute(count: Int, maxOuterRadius: CGFloat) -> RadialLayout {
        let minInner: CGFloat = 84
        let preferredIcon: CGFloat
        if count <= 4 {
            preferredIcon = 112
        } else if count <= 6 {
            preferredIcon = 102
        } else if count <= 8 {
            preferredIcon = 92
        } else if count <= 12 {
            preferredIcon = 82
        } else {
            preferredIcon = 74
        }

        let preferredRingWidth: CGFloat = max(102, preferredIcon + 28)
        guard count > 1 else {
            let outer = min(maxOuterRadius, minInner + preferredRingWidth)
            return RadialLayout(innerRadius: max(32, outer - preferredRingWidth),
                                outerRadius: outer,
                                iconSize: preferredIcon)
        }

        let minGap: CGFloat = 10
        let halfSector = CGFloat.pi / CGFloat(count)
        let sinHalf = max(sin(halfSector), 0.001)

        // Required center-circle radius so adjacent icons never overlap.
        let requiredMid = (preferredIcon + minGap) / (2 * sinHalf)
        let desiredMid = max(minInner + preferredRingWidth / 2, ceil(requiredMid))
        let desiredOuter = desiredMid + preferredRingWidth / 2

        if desiredOuter <= maxOuterRadius {
            let inner = max(minInner, desiredOuter - preferredRingWidth)
            return RadialLayout(innerRadius: inner,
                                outerRadius: desiredOuter,
                                iconSize: preferredIcon)
        }

        // Screen-bounded fallback: cap outer radius to screen and scale icon so
        // icons still never overlap.
        let clampedOuter = max(120, maxOuterRadius)
        // Solve: icon + gap <= 2 * (clampedOuter - (icon + 26)/2) * sinHalf
        // => icon * (1 + sinHalf) <= 2 * clampedOuter * sinHalf - 26 * sinHalf - gap
        let fittedIcon = floor((2 * clampedOuter * sinHalf - 26 * sinHalf - 8) / (1 + sinHalf))
        let finalIcon = min(preferredIcon, max(24, fittedIcon))
        let finalRingWidth = max(56, finalIcon + 26)
        let finalInner = max(32, clampedOuter - finalRingWidth)
        return RadialLayout(innerRadius: finalInner,
                            outerRadius: clampedOuter,
                            iconSize: finalIcon)
    }
}

private final class RadialOverlayView: NSView {
    var items: [RadialAppItem] = [] {
        didSet {
            icons = items.map { item in
                let icon = NSWorkspace.shared.icon(forFile: item.appPath)
                icon.size = NSSize(width: 256, height: 256)
                return icon
            }
            hoveredIndex = nil
            needsDisplay = true
        }
    }
    var outerRadius: CGFloat = 130
    var innerRadius: CGFloat = 42
    var baseIconSize: CGFloat = 58
    var onSelectApp: ((RadialAppItem) -> Void)?
    var onDismiss: (() -> Void)?

    private var icons: [NSImage] = []
    private var hoveredIndex: Int? {
        didSet {
            if oldValue != hoveredIndex {
                needsDisplay = true
                if hoveredIndex != nil {
                    NSCursor.pointingHand.set()
                } else {
                    NSCursor.arrow.set()
                }
            }
        }
    }
    private var trackingAreaRef: NSTrackingArea?

    override var isOpaque: Bool { false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    func updateHover(forWindowPoint windowPoint: NSPoint) {
        let local = convert(windowPoint, from: nil)
        hoveredIndex = sectorIndex(at: local)
    }

    func hoveredItemAtCurrentMouseLocation() -> RadialAppItem? {
        if let window = window {
            let screenPoint = NSEvent.mouseLocation
            let windowPoint = window.convertPoint(fromScreen: screenPoint)
            let local = convert(windowPoint, from: nil)
            if let index = sectorIndex(at: local), items.indices.contains(index) {
                return items[index]
            }
            return nil
        }
        if let index = hoveredIndex, items.indices.contains(index) {
            return items[index]
        }
        return nil
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        hoveredIndex = sectorIndex(at: point)
    }

    override func mouseExited(with event: NSEvent) {
        hoveredIndex = nil
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let index = sectorIndex(at: point), items.indices.contains(index) {
            onSelectApp?(items[index])
        } else {
            onDismiss?()
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onDismiss?()
    }

    private func sectorIndex(at point: NSPoint) -> Int? {
        guard !items.isEmpty else { return nil }
        let center = NSPoint(x: bounds.midX, y: bounds.midY)
        let dx = point.x - center.x
        let dy = point.y - center.y
        let distance = hypot(dx, dy)
        guard distance >= innerRadius && distance <= outerRadius else {
            return nil
        }
        if items.count == 1 {
            return 0
        }
        // Clockwise angle starting from 12 o'clock (+Y axis in AppKit coordinates).
        var angle = atan2(dx, dy)
        if angle < 0 {
            angle += 2 * .pi
        }
        let sectorAngle = (2 * .pi) / CGFloat(items.count)
        let shifted = (angle + sectorAngle / 2).truncatingRemainder(dividingBy: 2 * .pi)
        return Int(floor(shifted / sectorAngle)) % items.count
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setShouldAntialias(true)
        ctx.setAllowsAntialiasing(true)
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let count = items.count

        // Clip to the exact smooth donut ring so fills never bleed past the glass edge.
        let ringPath = CGMutablePath()
        ringPath.addArc(center: center, radius: outerRadius, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
        ringPath.addArc(center: center, radius: innerRadius, startAngle: 2 * .pi, endAngle: 0, clockwise: true)
        ringPath.closeSubpath()

        // Subtle tint over the frosted glass using the configured color.
        ctx.saveGState()
        ctx.addPath(ringPath)
        ctx.setFillColor(AppSettings.radialBackgroundColor.cgColor)
        ctx.fillPath(using: .evenOdd)
        ctx.restoreGState()

        // Soft translucent hover highlight without any hard divider or border lines.
        if let idx = hoveredIndex, count > 0 {
            let wedge = CGMutablePath()
            if count == 1 {
                wedge.addArc(center: center, radius: outerRadius, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
                wedge.addArc(center: center, radius: innerRadius, startAngle: 2 * .pi, endAngle: 0, clockwise: true)
                wedge.closeSubpath()
            } else {
                let sectorAngle = (2 * .pi) / CGFloat(count)
                let cwStart = CGFloat(idx) * sectorAngle - sectorAngle / 2
                let cwEnd = cwStart + sectorAngle
                let cgStart = .pi / 2 - cwStart
                let cgEnd = .pi / 2 - cwEnd

                wedge.addArc(center: center, radius: outerRadius, startAngle: cgStart, endAngle: cgEnd, clockwise: true)
                wedge.addArc(center: center, radius: innerRadius, startAngle: cgEnd, endAngle: cgStart, clockwise: false)
                wedge.closeSubpath()
            }

            ctx.saveGState()
            ctx.addPath(wedge)
            ctx.setFillColor(NSColor.white.withAlphaComponent(0.16).cgColor)
            ctx.fillPath()
            ctx.restoreGState()
        }

        // Draw large, easy-to-click app icons close to the cursor.
        if count > 0 {
            let iconMidRadius = (innerRadius + outerRadius) / 2
            let sectorAngle = (2 * .pi) / CGFloat(count)
            for i in 0..<count {
                let cwMid = count == 1 ? 0 : CGFloat(i) * sectorAngle
                let iconCenter = CGPoint(
                    x: center.x + sin(cwMid) * iconMidRadius,
                    y: center.y + cos(cwMid) * iconMidRadius
                )
                let isHovered = (hoveredIndex == i)
                let size = isHovered ? baseIconSize * 1.14 : baseIconSize
                let rect = NSRect(x: iconCenter.x - size / 2,
                                  y: iconCenter.y - size / 2,
                                  width: size,
                                  height: size)
                if isHovered {
                    ctx.saveGState()
                    ctx.setShadow(offset: CGSize(width: 0, height: -2),
                                  blur: 10,
                                  color: NSColor.black.withAlphaComponent(0.32).cgColor)
                    icons[i].draw(in: rect)
                    ctx.restoreGState()
                } else {
                    icons[i].draw(in: rect)
                }
            }
        }
    }
}

private final class RadialLauncherController {
    private let panel: RadialPalettePanel
    private let containerView: NSView
    private let effectView: NSVisualEffectView
    private let overlayView: RadialOverlayView

    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var globalKeyMonitor: Any?
    private var localKeyMonitor: Any?
    private var holdPollTimer: Timer?
    private var isHoldSession = false
    private var holdKeyCode: UInt32 = 0
    private var holdModifiers: UInt32 = 0
    private var animationGeneration = 0

    private static let shadowPadding: CGFloat = 16

    init() {
        let initialDiameter: CGFloat = 320
        let panelSize = initialDiameter + Self.shadowPadding * 2
        let panel = RadialPalettePanel(
            contentRect: NSRect(x: 0, y: 0, width: panelSize, height: panelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.ignoresMouseEvents = false
        panel.acceptsMouseMovedEvents = true
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        self.panel = panel

        let container = NSView(frame: NSRect(x: 0, y: 0, width: panelSize, height: panelSize))
        container.wantsLayer = true
        container.layer?.masksToBounds = false
        self.containerView = container

        let circleRect = NSRect(x: Self.shadowPadding,
                                y: Self.shadowPadding,
                                width: initialDiameter,
                                height: initialDiameter)

        let effectView = NSVisualEffectView(frame: circleRect)
        effectView.material = .fullScreenUI
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.alphaValue = 0.72
        effectView.wantsLayer = true
        self.effectView = effectView
        container.addSubview(effectView)

        let overlayView = RadialOverlayView(frame: circleRect)
        self.overlayView = overlayView
        container.addSubview(overlayView)

        panel.contentView = container

        overlayView.onSelectApp = { [weak self] item in
            self?.dismiss(animated: false)
            openRadialApp(item)
        }
        overlayView.onDismiss = { [weak self] in
            self?.dismiss(animated: true)
        }
    }

    var isVisible: Bool {
        panel.isVisible
    }

    func toggleAtMouseLocation() {
        if panel.isVisible {
            dismiss(animated: true)
        } else {
            showAtMouseLocation(holdMode: false, keyCode: 0, modifiers: 0)
        }
    }

    private func makeRingMaskImage(diameter: CGFloat, innerRadius: CGFloat) -> NSImage {
        let size = NSSize(width: diameter, height: diameter)
        return NSImage(size: size, flipped: false) { rect in
            NSGraphicsContext.current?.shouldAntialias = true
            let path = NSBezierPath(ovalIn: rect)
            let holeDiameter = innerRadius * 2
            let holeRect = NSRect(
                x: (diameter - holeDiameter) / 2,
                y: (diameter - holeDiameter) / 2,
                width: holeDiameter,
                height: holeDiameter
            )
            path.appendOval(in: holeRect)
            path.windingRule = .evenOdd
            NSColor.black.setFill()
            path.fill()
            return true
        }
    }

    func showAtMouseLocation(holdMode: Bool, keyCode: UInt32, modifiers: UInt32) {
        // Ignore key-repeat deliveries while the user is still holding the shortcut.
        if holdMode && isHoldSession && panel.isVisible {
            return
        }
        let items = RadialAppStore.load()
        let mouse = NSEvent.mouseLocation
        let targetScreen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let maxOuterRadius: CGFloat
        if let visible = targetScreen?.visibleFrame {
            maxOuterRadius = floor(min(visible.width, visible.height) * 0.47)
        } else {
            maxOuterRadius = 400
        }
        let layout = RadialLayout.compute(count: items.count, maxOuterRadius: maxOuterRadius)
        let outerRadius = layout.outerRadius
        let innerRadius = layout.innerRadius
        let diameter = outerRadius * 2
        let panelSize = diameter + Self.shadowPadding * 2

        overlayView.outerRadius = outerRadius
        overlayView.innerRadius = innerRadius
        overlayView.baseIconSize = layout.iconSize
        overlayView.items = items

        panel.setContentSize(NSSize(width: panelSize, height: panelSize))
        containerView.frame = NSRect(x: 0, y: 0, width: panelSize, height: panelSize)
        let circleRect = NSRect(x: Self.shadowPadding,
                                y: Self.shadowPadding,
                                width: diameter,
                                height: diameter)
        effectView.frame = circleRect
        effectView.maskImage = makeRingMaskImage(diameter: diameter, innerRadius: innerRadius)
        overlayView.frame = circleRect

        var origin: NSPoint
        if AppSettings.radialPositionMode == .screenCenter, let visible = targetScreen?.visibleFrame {
            origin = NSPoint(x: visible.midX - panelSize / 2, y: visible.midY - panelSize / 2)
        } else {
            origin = NSPoint(x: mouse.x - panelSize / 2, y: mouse.y - panelSize / 2)
            if let visible = targetScreen?.visibleFrame {
                let minX = visible.minX - Self.shadowPadding + 8
                let maxX = visible.maxX - panelSize + Self.shadowPadding - 8
                let minY = visible.minY - Self.shadowPadding + 8
                let maxY = visible.maxY - panelSize + Self.shadowPadding - 8
                origin.x = min(max(origin.x, minX), maxX)
                origin.y = min(max(origin.y, minY), maxY)
            }
        }
        panel.setFrameOrigin(NSPoint(x: origin.x.rounded(), y: origin.y.rounded()))
        let windowPoint = panel.convertPoint(fromScreen: mouse)
        overlayView.updateHover(forWindowPoint: windowPoint)

        isHoldSession = holdMode
        holdKeyCode = keyCode
        holdModifiers = modifiers
        stopHoldPoll()
        if holdMode {
            startHoldPoll()
        }

        installEventMonitors()

        animationGeneration += 1
        panel.alphaValue = 0
        panel.orderFrontRegardless()

        if let layer = containerView.layer {
            layer.removeAllAnimations()
            let scale = CABasicAnimation(keyPath: "transform")
            let fromTransform = centeredScaleTransform(0.86, size: containerView.bounds.size)
            scale.fromValue = NSValue(caTransform3D: fromTransform)
            scale.toValue = NSValue(caTransform3D: CATransform3DIdentity)
            scale.duration = 0.14
            scale.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(scale, forKey: "radialAppearScale")
        }

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.14
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            self.panel.animator().alphaValue = 1
        }
    }

    func handleHotKeyReleased() {
        guard isHoldSession, panel.isVisible else { return }
        if AppSettings.radialLaunchOnRelease, let item = overlayView.hoveredItemAtCurrentMouseLocation() {
            dismiss(animated: false)
            openRadialApp(item)
        } else {
            dismiss(animated: true)
        }
    }

    func dismiss(animated: Bool) {
        stopHoldPoll()
        isHoldSession = false
        removeEventMonitors()
        NSCursor.arrow.set()

        guard panel.isVisible else { return }
        animationGeneration += 1
        let generation = animationGeneration

        guard animated else {
            panel.orderOut(nil)
            panel.alphaValue = 1
            return
        }

        if let layer = containerView.layer {
            layer.removeAllAnimations()
            let scale = CABasicAnimation(keyPath: "transform")
            let toTransform = centeredScaleTransform(0.90, size: containerView.bounds.size)
            scale.fromValue = NSValue(caTransform3D: CATransform3DIdentity)
            scale.toValue = NSValue(caTransform3D: toTransform)
            scale.duration = 0.10
            scale.timingFunction = CAMediaTimingFunction(name: .easeIn)
            layer.add(scale, forKey: "radialDismissScale")
        }

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.10
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            self.panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self = self, self.animationGeneration == generation else { return }
            self.panel.orderOut(nil)
            self.panel.alphaValue = 1
        })
    }

    private func centeredScaleTransform(_ scale: CGFloat, size: CGSize) -> CATransform3D {
        let cx = size.width / 2
        let cy = size.height / 2
        var t = CATransform3DIdentity
        t = CATransform3DTranslate(t, cx, cy, 0)
        t = CATransform3DScale(t, scale, scale, 1)
        t = CATransform3DTranslate(t, -cx, -cy, 0)
        return t
    }

    private func startHoldPoll() {
        // Only poll modifier flags: Carbon's kEventHotKeyReleased authoritatively
        // reports releasing the main key without requiring Input Monitoring,
        // while NSEvent.modifierFlags catches releasing the modifier first.
        guard holdModifiers != 0 else { return }
        holdPollTimer = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { [weak self] _ in
            guard let self = self, self.isHoldSession, self.panel.isVisible else { return }
            if !self.requiredModifiersHeld(NSEvent.modifierFlags) {
                self.handleHotKeyReleased()
            }
        }
    }

    private func stopHoldPoll() {
        holdPollTimer?.invalidate()
        holdPollTimer = nil
    }

    private func requiredModifiersHeld(_ flags: NSEvent.ModifierFlags) -> Bool {
        if holdModifiers & UInt32(cmdKey) != 0 && !flags.contains(.command) { return false }
        if holdModifiers & UInt32(optionKey) != 0 && !flags.contains(.option) { return false }
        if holdModifiers & UInt32(controlKey) != 0 && !flags.contains(.control) { return false }
        if holdModifiers & UInt32(shiftKey) != 0 && !flags.contains(.shift) { return false }
        return true
    }

    private func installEventMonitors() {
        removeEventMonitors()
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            DispatchQueue.main.async {
                self?.dismiss(animated: true)
            }
        }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            guard let self = self, self.panel.isVisible else { return event }
            if event.window !== self.panel {
                self.dismiss(animated: true)
            } else {
                let pt = event.locationInWindow
                if !self.effectView.frame.contains(pt) {
                    self.dismiss(animated: true)
                    return nil
                }
            }
            return event
        }
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if event.keyCode == UInt16(kVK_Escape) {
                DispatchQueue.main.async {
                    self?.dismiss(animated: true)
                }
            }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self = self, self.panel.isVisible else { return event }
            if event.keyCode == UInt16(kVK_Escape) {
                self.dismiss(animated: true)
                return nil
            }
            return event
        }
    }

    private func removeEventMonitors() {
        if let monitor = globalMouseMonitor {
            NSEvent.removeMonitor(monitor)
            globalMouseMonitor = nil
        }
        if let monitor = localMouseMonitor {
            NSEvent.removeMonitor(monitor)
            localMouseMonitor = nil
        }
        if let monitor = globalKeyMonitor {
            NSEvent.removeMonitor(monitor)
            globalKeyMonitor = nil
        }
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
    }
}

private let radialLauncherController = RadialLauncherController()

private final class AppDelegate: NSObject, NSApplicationDelegate {
    var settingsController: SettingsWindowController?

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settingsController?.show()
        return true
    }
}

// MARK: - Main

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

/// The installed app and a copy in dist/ share a bundle identifier, register
/// the same global hot keys and would both act on every press. Keep a single
/// instance; during an upgrade the previous copy may still be exiting, so wait
/// briefly before stepping aside.
private let otherInstances: () -> [NSRunningApplication] = {
    let bundleID = Bundle.main.bundleIdentifier ?? "local.tgs.keypilot"
    return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        .filter { $0.processIdentifier != getpid() }
}
var waitAttempts = 0
while !otherInstances().isEmpty && waitAttempts < 15 {
    usleep(100_000)
    waitAttempts += 1
}
if !otherInstances().isEmpty {
    // A successful exit matters: the LaunchAgent only relaunches failures.
    exit(0)
}

private let settingsController = SettingsWindowController()
private let appDelegate = AppDelegate()
private let statusBarController = StatusBarController(settingsController: settingsController)

settingsController.statusBarController = statusBarController
appDelegate.settingsController = settingsController
app.delegate = appDelegate

installHotKeyHandler()

let environment = ProcessInfo.processInfo.environment
let launchedByAgent = environment["XPC_SERVICE_NAME"] == "local.tgs.keypilot"

private let failures = applyHotKeys()
// Ask for Accessibility once at launch; macOS only shows this when untrusted.
_ = isTrusted(prompt: true)
if !launchedByAgent {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
        settingsController.show()
        settingsController.reportRegistrationFailures(failures)
    }
}

app.run()