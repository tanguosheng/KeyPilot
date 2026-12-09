import AppKit
import UniformTypeIdentifiers

final class CustomAppsSettingsTab: NSObject, SettingsTabPage {
    let tabTitle = "应用启动"
    let tabSymbolName = "square.grid.2x2"
    weak var delegate: SettingsTabDelegate? {
        didSet { systemSettingsGroup.delegate = delegate }
    }

    private let systemSettingsGroup = BuiltInHotKeyRowGroup()
    private var customRecorders: [String: ShortcutRecorderView] = [:]
    private var pendingCustomApps: [CustomAppHotKey] = CustomAppHotKeyStore.load()
    private var builtInSystemSettingsRow: NSStackView?
    private var listStack: NSStackView?
    private var emptyLabel: NSTextField?

    func buildView(innerWidth: CGFloat) -> NSView {
        let section = makeCustomAppsSection(innerWidth: innerWidth)
        return SettingsUI.makeTabContainer(sections: [section], width: innerWidth, fillHeight: true)
    }

    func reloadFromSaved() {
        systemSettingsGroup.reload(ids: [.openSystemSettings])
        pendingCustomApps = CustomAppHotKeyStore.load()
        rebuildList()
    }

    func applyDefaults() {
        systemSettingsGroup.applyDefaults(ids: [.openSystemSettings])
    }

    func commitToStorage() {
        systemSettingsGroup.commit(ids: [.openSystemSettings])
        CustomAppHotKeyStore.save(pendingCustomApps)
    }

    func endRecording() {
        systemSettingsGroup.endRecording()
        for recorder in customRecorders.values {
            recorder.endRecording()
        }
    }

    var isRecording: Bool {
        systemSettingsGroup.isRecording || customRecorders.values.contains { $0.isRecording }
    }

    var stagedShortcuts: [StagedShortcutEntry] {
        var entries = systemSettingsGroup.stagedEntries(ids: [.openSystemSettings])
        for item in pendingCustomApps {
            guard let keyCode = item.keyCode, let modifiers = item.modifiers else { continue }
            entries.append(
                StagedShortcutEntry(
                    id: "custom-\(item.id)",
                    title: "打开 \(item.appName)",
                    keyCode: keyCode,
                    modifiers: modifiers,
                    isEnabled: item.isEnabled
                )
            )
        }
        return entries
    }

    func updateCustomShortcut(for itemID: String, keyCode: UInt32, modifiers: UInt32) {
        guard let idx = pendingCustomApps.firstIndex(where: { $0.id == itemID }) else { return }
        pendingCustomApps[idx].keyCode = keyCode
        pendingCustomApps[idx].modifiers = modifiers
    }

    // MARK: - View Construction

    private func makeCustomAppsSection(innerWidth: CGFloat) -> NSStackView {
        let titleLabel = SettingsUI.headerLabel("自定义应用快捷键")
        let addButton = NSButton(title: "+ 添加应用…", target: self, action: #selector(addCustomApp))
        addButton.bezelStyle = .rounded
        addButton.controlSize = .small
        addButton.toolTip = "选择系统中的任意应用程序并为其配置全局快捷键"

        let titleRow = NSStackView(views: [titleLabel, SettingsUI.trailingSpacer(), addButton])
        titleRow.orientation = .horizontal
        titleRow.alignment = .centerY

        let appHeader = SettingsUI.headerLabel("应用")
        appHeader.widthAnchor.constraint(equalToConstant: 170).isActive = true
        let shortcutHeader = SettingsUI.headerLabel("快捷键")
        shortcutHeader.widthAnchor.constraint(equalToConstant: 150).isActive = true
        let enabledHeader = SettingsUI.headerLabel("启用")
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

        let headerRow = NSStackView(views: [
            appHeader, shortcutHeader, SettingsUI.trailingSpacer(),
            enabledHeader, deleteHeader, scrollerInsetHeader,
        ])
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
        self.listStack = listStack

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
        self.emptyLabel = emptyLabel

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

        rebuildList()
        return section
    }

    private func makeBuiltInSystemSettingsRow() -> NSStackView {
        let id: HotKeyID = .openSystemSettings
        let icon: NSImage
        if let appURL = NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: AppIdentifiers.systemSettingsBundleID
        ) {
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

        let builtInRow = systemSettingsGroup.makeRow(for: id)
        // Extract recorder & switch created by BuiltInHotKeyRowGroup to match 150px width & 24px delete spacer
        let recorder = systemSettingsGroup.recorders[id]!
        recorder.widthAnchor.constraint(equalToConstant: 150).isActive = true
        let toggle = systemSettingsGroup.switches[id]!
        _ = builtInRow // keep references inside BuiltInHotKeyRowGroup

        let deletePlaceholder = NSView()
        deletePlaceholder.translatesAutoresizingMaskIntoConstraints = false
        deletePlaceholder.widthAnchor.constraint(equalToConstant: 24).isActive = true
        deletePlaceholder.heightAnchor.constraint(equalToConstant: 24).isActive = true

        let row = NSStackView(views: [appBox, recorder, SettingsUI.trailingSpacer(), toggle, deletePlaceholder])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 10
        return row
    }

    private func rebuildList() {
        guard let listStack else { return }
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
            if let emptyLabel {
                emptyLabel.isHidden = false
                listStack.setCustomSpacing(24, after: systemRow)
                listStack.addArrangedSubview(emptyLabel)
                emptyLabel.widthAnchor.constraint(equalTo: listStack.widthAnchor).isActive = true
            }
        } else {
            listStack.setCustomSpacing(8, after: systemRow)
            emptyLabel?.isHidden = true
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

        let recorder = ShortcutRecorderView(keyCode: item.keyCode ?? 0, modifiers: item.modifiers ?? 0)
        recorder.hasShortcut = (item.keyCode != nil && item.modifiers != nil)
        recorder.isFunctionEnabled = item.isEnabled
        recorder.toolTip = "点击后按下打开“\(item.appName)”的快捷键"
        let itemID = item.id
        recorder.onBeginRecording = {
            HotKeyManager.shared.unregisterAll()
        }
        recorder.onCommit = { [weak self] keyCode, modifiers in
            self?.delegate?.tabDidCommitCustomShortcut(for: itemID, keyCode: keyCode, modifiers: modifiers) ?? false
        }
        recorder.onCancel = {
            _ = HotKeyManager.shared.applyHotKeys()
        }
        recorder.widthAnchor.constraint(equalToConstant: 150).isActive = true
        recorder.heightAnchor.constraint(equalToConstant: 26).isActive = true
        customRecorders[item.id] = recorder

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

        let row = NSStackView(views: [appBox, recorder, SettingsUI.trailingSpacer(), toggle, deleteButton])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 10
        return row
    }

    // MARK: - Actions

    @objc private func addCustomApp() {
        if isRecording {
            endRecording()
            _ = HotKeyManager.shared.applyHotKeys()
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
            guard let self else { return }
            let path = url.path
            if self.pendingCustomApps.contains(where: { $0.appPath == path }) {
                let alert = NSAlert()
                alert.messageText = "该应用已在列表中"
                alert.informativeText = "“\(FileManager.default.displayName(atPath: path))”已经添加过了，可以直接修改它的快捷键。"
                self.delegate?.tabPresentAlert(alert)
                return
            }
            let appName = FileManager.default.displayName(atPath: path)
            let bundleID = Bundle(url: url)?.bundleIdentifier
            let item = CustomAppHotKey(
                id: UUID().uuidString,
                appName: appName,
                appPath: path,
                bundleIdentifier: bundleID,
                keyCode: nil,
                modifiers: nil,
                isEnabled: true
            )
            self.pendingCustomApps.append(item)
            self.rebuildList()
            self.delegate?.tabDidMarkChanged()
        }

        if let window = delegate?.hostWindow, window.isVisible {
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
        delegate?.tabWillToggleBuiltInHotKey()
        let enabled = sender.state == .on
        pendingCustomApps[index].isEnabled = enabled
        customRecorders[pendingCustomApps[index].id]?.isFunctionEnabled = enabled
        _ = HotKeyManager.shared.applyHotKeys()
        delegate?.tabDidMarkChanged()
    }

    @objc private func deleteCustomApp(_ sender: NSButton) {
        let index = sender.tag
        guard pendingCustomApps.indices.contains(index) else { return }
        if isRecording {
            endRecording()
            _ = HotKeyManager.shared.applyHotKeys()
        }
        pendingCustomApps.remove(at: index)
        rebuildList()
        delegate?.tabDidMarkChanged()
    }
}
