import AppKit

final class StatusBarController: NSObject {
    private let onOpenSettings: () -> Void
    private let onOpenAbout: () -> Void
    private let isHotKeysPaused: () -> Bool
    private let onTogglePauseHotKeys: () -> Void
    private let availableUpdateVersion: () -> String?
    private let onOpenUpdate: () -> Void
    private var statusItem: NSStatusItem?

    init(
        onOpenSettings: @escaping () -> Void,
        onOpenAbout: @escaping () -> Void,
        isHotKeysPaused: @escaping () -> Bool,
        onTogglePauseHotKeys: @escaping () -> Void,
        availableUpdateVersion: @escaping () -> String?,
        onOpenUpdate: @escaping () -> Void
    ) {
        self.onOpenSettings = onOpenSettings
        self.onOpenAbout = onOpenAbout
        self.isHotKeysPaused = isHotKeysPaused
        self.onTogglePauseHotKeys = onTogglePauseHotKeys
        self.availableUpdateVersion = availableUpdateVersion
        self.onOpenUpdate = onOpenUpdate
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
            }
            statusItem = item
            refreshPausedState()
        } else {
            if let statusItem = statusItem {
                NSStatusBar.system.removeStatusItem(statusItem)
            }
            statusItem = nil
        }
    }

    func refreshPausedState() {
        let paused = isHotKeysPaused()
        statusItem?.button?.appearsDisabled = paused
        statusItem?.button?.toolTip = paused
            ? "KeyPilot（已暂停快捷键）：点击打开设置，右键恢复"
            : "KeyPilot：点击打开设置，右键查看更多"
    }

    @objc private func handleClick(_ sender: Any?) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showMenu()
        } else {
            onOpenSettings()
        }
    }

    private func showMenu() {
        guard let statusItem = statusItem else { return }
        let menu = NSMenu()

        let pauseItem = NSMenuItem(
            title: "暂停快捷键",
            action: #selector(togglePauseHotKeys),
            keyEquivalent: ""
        )
        pauseItem.target = self
        pauseItem.state = isHotKeysPaused() ? .on : .off
        menu.addItem(pauseItem)
        menu.addItem(.separator())

        if let version = availableUpdateVersion() {
            let updateItem = NSMenuItem(
                title: "发现新版本 v\(version)…",
                action: #selector(openUpdate),
                keyEquivalent: ""
            )
            updateItem.target = self
            menu.addItem(updateItem)
            menu.addItem(.separator())
        }

        let settingsItem = NSMenuItem(title: "设置…", action: #selector(openSettings), keyEquivalent: "")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let aboutItem = NSMenuItem(title: "关于 KeyPilot", action: #selector(openAbout), keyEquivalent: "")
        aboutItem.target = self
        menu.addItem(aboutItem)
        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 KeyPilot", action: #selector(quit), keyEquivalent: "")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func togglePauseHotKeys() { onTogglePauseHotKeys() }
    @objc private func openUpdate() { onOpenUpdate() }
    @objc private func openSettings() { onOpenSettings() }
    @objc private func openAbout() { onOpenAbout() }
    @objc private func quit() { NSApp.terminate(nil) }
}
