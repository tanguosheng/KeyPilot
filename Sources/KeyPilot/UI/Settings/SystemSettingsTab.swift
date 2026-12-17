import AppKit

final class SystemSettingsTab: NSObject, SettingsTabPage {
    let tabTitle = "窗口与系统"
    let tabSymbolName = "macwindow"
    weak var delegate: SettingsTabDelegate? {
        didSet { rowGroup.delegate = delegate }
    }

    private let rowGroup = BuiltInHotKeyRowGroup()
    private var finderTargetLabel: NSTextField?
    private var finderOpenModePopup: NSPopUpButton?
    private var finderOtherSpaceCheckbox: NSButton?
    private var unminimizeCheckbox: NSButton?
    private var pendingFinderPath: String? = AppSettings.finderPath

    func buildView(innerWidth: CGFloat) -> NSView {
        var shortcutRows: [NSView] = [SettingsUI.makeHeaderRow()]
        for id in HotKeyID.systemCases {
            shortcutRows.append(rowGroup.makeRow(for: id))
            if id == .openFinder {
                shortcutRows.append(makeFinderTargetRow())
                shortcutRows.append(makeFinderOpenModeRow())
                shortcutRows.append(makeFinderOtherSpaceRow())
            }
        }
        let shortcutsSection = SettingsUI.makeSection("窗口与系统快捷键", rows: shortcutRows)

        let unminimize = NSButton(
            checkboxWithTitle: "切换应用时自动展开最小化窗口",
            target: self,
            action: #selector(toggleUnminimize(_:))
        )
        unminimize.state = AppSettings.unminimizeActivatedApp ? .on : .off
        unminimize.toolTip = "切换到已最小化的应用时，自动恢复它的窗口；访达不处理，避免点击桌面时误触发"
        unminimizeCheckbox = unminimize
        let hintRow = SettingsUI.makeIndentedHint(
            "用 ⌘Tab 等方式切到已最小化的应用时，自动把窗口弹出来（访达除外）。",
            maxWidth: innerWidth - 25
        )
        let behaviorSection = SettingsUI.makeSection("窗口行为", rows: [unminimize, hintRow])

        return SettingsUI.makeTabContainer(sections: [shortcutsSection, behaviorSection], width: innerWidth)
    }

    func reloadFromSaved() {
        rowGroup.reload(ids: HotKeyID.systemCases)
        pendingFinderPath = AppSettings.finderPath
        updateFinderTargetLabel()
        selectFinderOpenMode(AppSettings.finderOpenMode)
        finderOtherSpaceCheckbox?.state = AppSettings.finderNewWindowWhenOnlyInOtherSpace ? .on : .off
        updateFinderModeControlsEnabled()
        unminimizeCheckbox?.state = AppSettings.unminimizeActivatedApp ? .on : .off
    }

    func applyDefaults() {
        rowGroup.applyDefaults(ids: HotKeyID.systemCases)
        pendingFinderPath = nil
        updateFinderTargetLabel()
        selectFinderOpenMode(AppSettings.defaultFinderOpenMode)
        finderOtherSpaceCheckbox?.state = AppSettings.defaultFinderNewWindowWhenOnlyInOtherSpace ? .on : .off
        updateFinderModeControlsEnabled()
        unminimizeCheckbox?.state = .on
    }

    func commitToStorage() {
        rowGroup.commit(ids: HotKeyID.systemCases)
        AppSettings.setFinderPath(pendingFinderPath)
        AppSettings.setFinderOpenMode(selectedFinderOpenMode())
        AppSettings.setFinderNewWindowWhenOnlyInOtherSpace(finderOtherSpaceCheckbox?.state == .on)
        AppSettings.setUnminimizeActivatedApp(unminimizeCheckbox?.state == .on)
    }

    func endRecording() {
        rowGroup.endRecording()
    }

    var isRecording: Bool {
        rowGroup.isRecording
    }

    var stagedShortcuts: [StagedShortcutEntry] {
        rowGroup.stagedEntries(ids: HotKeyID.systemCases)
    }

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
        chooseButton.controlSize = .small
        chooseButton.bezelStyle = .rounded

        let row = NSStackView(views: [caption, label, chooseButton])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 12
        return row
    }

    private func makeFinderOpenModeRow() -> NSStackView {
        let caption = NSTextField(labelWithString: "打开方式")
        caption.font = .systemFont(ofSize: 11)
        caption.textColor = .secondaryLabelColor
        caption.widthAnchor.constraint(equalToConstant: 170).isActive = true

        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        popup.controlSize = .small
        for mode in FinderOpenMode.allCases {
            popup.addItem(withTitle: mode.title)
            popup.lastItem?.representedObject = mode.rawValue
        }
        popup.target = self
        popup.action = #selector(changeFinderOpenMode(_:))
        popup.toolTip = "选择按下快捷键时是每次新建访达窗口，还是将已有窗口恢复到前台并新建标签页"
        popup.widthAnchor.constraint(equalToConstant: 210).isActive = true
        finderOpenModePopup = popup
        selectFinderOpenMode(AppSettings.finderOpenMode)

        let row = NSStackView(views: [caption, popup, SettingsUI.trailingSpacer()])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 12
        return row
    }

    private func makeFinderOtherSpaceRow() -> NSStackView {
        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.widthAnchor.constraint(equalToConstant: 170).isActive = true
        spacer.heightAnchor.constraint(equalToConstant: 1).isActive = true

        let checkbox = NSButton(
            checkboxWithTitle: "已有访达窗口在其他屏幕或桌面空间时，在当前桌面新建窗口",
            target: self,
            action: #selector(toggleFinderOtherSpace(_:))
        )
        checkbox.controlSize = .small
        checkbox.font = .systemFont(ofSize: 11)
        checkbox.state = AppSettings.finderNewWindowWhenOnlyInOtherSpace ? .on : .off
        checkbox.toolTip = "仅在“恢复旧窗口并新建标签页”模式下生效：当前屏幕的当前桌面空间没有访达窗口且没有最小化窗口时，直接在当前桌面新建窗口，避免切到另一块屏幕或其他桌面空间"
        finderOtherSpaceCheckbox = checkbox
        updateFinderModeControlsEnabled()

        let row = NSStackView(views: [spacer, checkbox, SettingsUI.trailingSpacer()])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 12
        return row
    }

    private func selectedFinderOpenMode() -> FinderOpenMode {
        guard let raw = finderOpenModePopup?.selectedItem?.representedObject as? String,
              let mode = FinderOpenMode(rawValue: raw) else {
            return AppSettings.defaultFinderOpenMode
        }
        return mode
    }

    private func selectFinderOpenMode(_ mode: FinderOpenMode) {
        guard let popup = finderOpenModePopup else { return }
        if let index = popup.itemArray.firstIndex(where: { ($0.representedObject as? String) == mode.rawValue }) {
            popup.selectItem(at: index)
        }
    }

    private func updateFinderModeControlsEnabled() {
        finderOtherSpaceCheckbox?.isEnabled = selectedFinderOpenMode() == .reuseWindowNewTab
    }

    @objc private func changeFinderOpenMode(_ sender: NSPopUpButton) {
        updateFinderModeControlsEnabled()
        delegate?.tabDidMarkChanged()
    }

    @objc private func toggleFinderOtherSpace(_ sender: NSButton) {
        delegate?.tabDidMarkChanged()
    }

    @objc private func chooseFinderTarget() {
        delegate?.tabWillToggleBuiltInHotKey()
        _ = HotKeyManager.shared.applyHotKeys()

        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.prompt = "选择"
        panel.message = "选择“打开访达”快捷键要打开的文件夹"
        panel.directoryURL = URL(fileURLWithPath: pendingFinderPath ?? NSHomeDirectory())

        if let window = delegate?.hostWindow, window.isVisible {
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
        delegate?.tabDidMarkChanged()
    }

    private func updateFinderTargetLabel() {
        let path = pendingFinderPath ?? NSHomeDirectory()
        let abbreviated = (path as NSString).abbreviatingWithTildeInPath
        finderTargetLabel?.stringValue = pendingFinderPath == nil ? "主目录（\(abbreviated)）" : abbreviated
        finderTargetLabel?.toolTip = path
    }

    @objc private func toggleUnminimize(_ sender: NSButton) {
        delegate?.tabDidMarkChanged()
    }
}
