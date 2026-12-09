import AppKit

final class StatusBarController: NSObject {
    private let onOpenSettings: () -> Void
    private let onOpenAbout: () -> Void
    private var statusItem: NSStatusItem?

    init(onOpenSettings: @escaping () -> Void, onOpenAbout: @escaping () -> Void) {
        self.onOpenSettings = onOpenSettings
        self.onOpenAbout = onOpenAbout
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
            onOpenSettings()
        }
    }

    private func showMenu() {
        guard let statusItem = statusItem else { return }
        let menu = NSMenu()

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

    @objc private func openSettings() { onOpenSettings() }
    @objc private func openAbout() { onOpenAbout() }
    @objc private func quit() { NSApp.terminate(nil) }
}
