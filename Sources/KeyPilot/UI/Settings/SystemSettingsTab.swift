import AppKit

final class SystemSettingsTab: NSObject, SettingsTabPage {
    let tabTitle = "窗口与系统"
    let tabSymbolName = "macwindow"
    weak var delegate: SettingsTabDelegate? {
        didSet { rowGroup.delegate = delegate }
    }

    private let rowGroup = BuiltInHotKeyRowGroup()
    private var finderTargetLabel: NSTextField?
    private var unminimizeCheckbox: NSButton?
    private var pendingFinderPath: String? = AppSettings.finderPath

    func buildView(innerWidth: CGFloat) -> NSView {
        var shortcutRows: [NSView] = [SettingsUI.makeHeaderRow()]
        for id in HotKeyID.systemCases {
            shortcutRows.append(rowGroup.makeRow(for: id))
            if id == .openFinder {
                shortcutRows.append(makeFinderTargetRow())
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
        unminimizeCheckbox?.state = AppSettings.unminimizeActivatedApp ? .on : .off
    }

    func applyDefaults() {
        rowGroup.applyDefaults(ids: HotKeyID.systemCases)
        pendingFinderPath = nil
        updateFinderTargetLabel()
        unminimizeCheckbox?.state = .on
    }

    func commitToStorage() {
        rowGroup.commit(ids: HotKeyID.systemCases)
        AppSettings.setFinderPath(pendingFinderPath)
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
