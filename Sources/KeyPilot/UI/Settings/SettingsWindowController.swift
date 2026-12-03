import AppKit

final class SettingsWindowController: NSWindowController, NSWindowDelegate, SettingsTabDelegate {
    private static let contentWidth: CGFloat = 560
    private static let contentInset: CGFloat = 22

    private let systemTab = SystemSettingsTab()
    private let musicTab = MusicSettingsTab()
    private let customAppsTab = CustomAppsSettingsTab()
    private let radialTab = RadialSettingsTab()
    private let generalTab = GeneralSettingsTab()

    private lazy var tabs: [SettingsTabPage] = [
        systemTab,
        musicTab,
        customAppsTab,
        radialTab,
        generalTab,
    ]

    private var saveButton: NSButton?
    private var tabControl: NSSegmentedControl?
    private var tabView: NSTabView?
    private var saveNoticeView: SaveNoticeView?
    private var saveNoticeHideWorkItem: DispatchWorkItem?
    private var saveNoticeGeneration = 0

    private var hasUnsavedChanges = false {
        didSet { saveButton?.isEnabled = hasUnsavedChanges }
    }

    weak var statusBarController: StatusBarController?

    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: Self.contentWidth, height: 500),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: true
        )
        window.title = "KeyPilot 设置"
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
        window.delegate = self

        for tab in tabs {
            if let system = tab as? SystemSettingsTab { system.delegate = self }
            if let music = tab as? MusicSettingsTab { music.delegate = self }
            if let custom = tab as? CustomAppsSettingsTab { custom.delegate = self }
            if let radial = tab as? RadialSettingsTab { radial.delegate = self }
            if let general = tab as? GeneralSettingsTab { general.delegate = self }
        }
        buildContent()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Window Lifecycle

    func windowWillClose(_ notification: Notification) {
        hideSaveNoticeImmediately()
        NSColorPanel.shared.close()
        reloadFromSaved()
    }

    func show() {
        guard let window else { return }
        if !window.isVisible {
            reloadFromSaved()
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func reportRegistrationFailures(_ failures: [String]) {
        guard !failures.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = "部分快捷键未能注册"
        alert.informativeText = "以下快捷键可能已被其他应用占用：\(failures.joined(separator: "、"))。请换一个组合键，或取消勾选该功能。"
        presentAlert(alert)
    }

    // MARK: - SettingsTabDelegate

    var hostWindow: NSWindow? { window }

    func tabDidMarkChanged() {
        hasUnsavedChanges = true
    }

    func tabWillToggleBuiltInHotKey() {
        endAllRecordings()
    }

    func tabDidCommitBuiltInShortcut(for id: HotKeyID, keyCode: UInt32, modifiers: UInt32) -> Bool {
        if let conflict = findConflict(excludingID: "builtin-\(id.rawValue)", keyCode: keyCode, modifiers: modifiers) {
            presentConflictAlert(conflictTitle: conflict.title, isEnabled: conflict.isEnabled, keyCode: keyCode, modifiers: modifiers)
            return false
        }
        _ = HotKeyManager.shared.applyHotKeys()
        hasUnsavedChanges = true
        return true
    }

    func tabDidCommitCustomShortcut(for itemID: String, keyCode: UInt32, modifiers: UInt32) -> Bool {
        if let conflict = findConflict(excludingID: "custom-\(itemID)", keyCode: keyCode, modifiers: modifiers) {
            presentConflictAlert(conflictTitle: conflict.title, isEnabled: conflict.isEnabled, keyCode: keyCode, modifiers: modifiers)
            return false
        }
        customAppsTab.updateCustomShortcut(for: itemID, keyCode: keyCode, modifiers: modifiers)
        _ = HotKeyManager.shared.applyHotKeys()
        hasUnsavedChanges = true
        return true
    }

    func tabPresentAlert(_ alert: NSAlert) {
        presentAlert(alert)
    }

    func tabShowToastPreview() {
        ToastController.shared.refreshAppearance()
    }

    // MARK: - UI Construction

    private func buildContent() {
        guard let content = window?.contentView else { return }
        let innerWidth = Self.contentWidth - Self.contentInset * 2

        let root = NSStackView()
        root.translatesAutoresizingMaskIntoConstraints = false
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 16

        let tabControl = NSSegmentedControl(
            labels: tabs.map(\.tabTitle),
            trackingMode: .selectOne,
            target: self,
            action: #selector(switchTab(_:))
        )
        tabControl.segmentDistribution = .fillEqually
        tabControl.selectedSegment = 0
        tabControl.translatesAutoresizingMaskIntoConstraints = false
        self.tabControl = tabControl

        let tabView = NSTabView()
        tabView.tabViewType = .noTabsNoBorder
        tabView.drawsBackground = false
        tabView.translatesAutoresizingMaskIntoConstraints = false
        self.tabView = tabView

        for tab in tabs {
            let item = NSTabViewItem(identifier: tab.tabTitle)
            item.view = tab.buildView(innerWidth: innerWidth)
            tabView.addTabViewItem(item)
        }
        tabView.selectTabViewItem(at: 0)

        let resetButton = NSButton(title: "恢复默认", target: self, action: #selector(resetDefaults))
        resetButton.bezelStyle = .rounded

        let quitButton = NSButton(title: "退出 KeyPilot", target: self, action: #selector(quitApp))
        quitButton.bezelStyle = .rounded

        let saveButton = NSButton(title: "保存", target: self, action: #selector(saveSettings))
        saveButton.bezelStyle = .rounded
        saveButton.keyEquivalent = "\r"
        saveButton.isEnabled = false
        self.saveButton = saveButton

        let footer = NSStackView(views: [resetButton, SettingsUI.trailingSpacer(), quitButton, saveButton])
        footer.orientation = .horizontal
        footer.alignment = .centerY
        footer.spacing = 10

        root.addArrangedSubview(tabControl)
        root.addArrangedSubview(tabView)
        root.addArrangedSubview(footer)
        tabControl.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        tabView.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        footer.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true

        content.addSubview(root)

        let saveNotice = SaveNoticeView()
        content.addSubview(saveNotice)
        self.saveNoticeView = saveNotice

        NSLayoutConstraint.activate([
            root.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            root.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: Self.contentInset),
            root.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -Self.contentInset),
            root.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
            tabView.heightAnchor.constraint(equalToConstant: 440),
            saveNotice.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            saveNotice.centerYAnchor.constraint(equalTo: content.centerYAnchor),
        ])
    }

    @objc private func switchTab(_ sender: NSSegmentedControl) {
        let index = sender.selectedSegment
        guard tabs.indices.contains(index) else { return }
        if hasAnyRecording() {
            endAllRecordings()
            _ = HotKeyManager.shared.applyHotKeys()
        }
        tabView?.selectTabViewItem(at: index)
    }

    // MARK: - Actions

    @objc private func resetDefaults() {
        endAllRecordings()
        for tab in tabs {
            tab.applyDefaults()
        }
        window?.makeFirstResponder(nil)
        _ = HotKeyManager.shared.applyHotKeys()
        hasUnsavedChanges = true
    }

    @objc private func saveSettings() {
        guard hasUnsavedChanges else { return }
        window?.makeFirstResponder(nil)
        endAllRecordings()

        if let conflict = firstEnabledConflict() {
            let alert = NSAlert()
            alert.messageText = "快捷键冲突"
            alert.informativeText = "“\(conflict.firstTitle)”和“\(conflict.secondTitle)”都使用了 "
                + "\(ShortcutFormatter.description(keyCode: conflict.keyCode, modifiers: conflict.modifiers))。"
                + "请先修改其中一个，再点击保存。"
            presentAlert(alert)
            return
        }

        for tab in tabs {
            tab.commitToStorage()
        }

        statusBarController?.setVisible(generalTab.showsStatusBarIcon)
        ToastController.shared.refreshAppearance()
        RadialLauncherController.shared.refreshAppearance()
        let failures = HotKeyManager.shared.applyHotKeys()
        reloadFromSaved()
        if failures.isEmpty {
            showSaveNotice()
        } else {
            reportRegistrationFailures(failures)
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - Conflict Detection & Reload

    private func allStagedShortcuts() -> [StagedShortcutEntry] {
        tabs.flatMap(\.stagedShortcuts)
    }

    private func findConflict(excludingID: String, keyCode: UInt32, modifiers: UInt32) -> StagedShortcutEntry? {
        allStagedShortcuts().first { entry in
            entry.id != excludingID && entry.keyCode == keyCode && entry.modifiers == modifiers
        }
    }

    private func firstEnabledConflict() -> (firstTitle: String, secondTitle: String, keyCode: UInt32, modifiers: UInt32)? {
        var seen: [String: String] = [:]
        for entry in allStagedShortcuts() where entry.isEnabled {
            let key = "\(entry.keyCode)-\(entry.modifiers)"
            if let first = seen[key] {
                return (first, entry.title, entry.keyCode, entry.modifiers)
            }
            seen[key] = entry.title
        }
        return nil
    }

    private func presentConflictAlert(conflictTitle: String, isEnabled: Bool, keyCode: UInt32, modifiers: UInt32) {
        let alert = NSAlert()
        alert.messageText = "快捷键冲突"
        var detail = "“\(conflictTitle)”已经使用了 \(ShortcutFormatter.description(keyCode: keyCode, modifiers: modifiers))。"
        if !isEnabled {
            detail += "该功能当前未启用，启用后会产生冲突。"
        }
        alert.informativeText = detail + "请换一个组合键。"
        presentAlert(alert)
    }

    private func presentAlert(_ alert: NSAlert) {
        if let window, window.isVisible {
            alert.beginSheetModal(for: window, completionHandler: nil)
        } else {
            alert.runModal()
        }
    }

    private func reloadFromSaved() {
        let wasRecording = hasAnyRecording()
        endAllRecordings()
        for tab in tabs {
            tab.reloadFromSaved()
        }
        hasUnsavedChanges = false
        if wasRecording {
            _ = HotKeyManager.shared.applyHotKeys()
        }
    }

    private func hasAnyRecording() -> Bool {
        tabs.contains { $0.isRecording }
    }

    private func endAllRecordings() {
        for tab in tabs {
            tab.endRecording()
        }
    }

    // MARK: - Save Notice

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
            guard let self, let notice, self.saveNoticeGeneration == generation else { return }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.25
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                notice.animator().alphaValue = 0
            }, completionHandler: { [weak self, weak notice] in
                guard let self, let notice, self.saveNoticeGeneration == generation else { return }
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
}
