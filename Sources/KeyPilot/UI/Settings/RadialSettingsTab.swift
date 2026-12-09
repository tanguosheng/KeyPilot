import AppKit
import UniformTypeIdentifiers

final class RadialSettingsTab: NSObject, SettingsTabPage, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private static let dragPasteboardType = NSPasteboard.PasteboardType("local.tgs.keypilot.radial-app-row")

    let tabTitle = "应用圆盘"
    let tabSymbolName = "circle.grid.cross"
    weak var delegate: SettingsTabDelegate? {
        didSet { rowGroup.delegate = delegate }
    }

    private let rowGroup = BuiltInHotKeyRowGroup()
    private var pendingRadialApps: [RadialAppItem] = RadialAppStore.load()
    private var radialAppsTableView: NSTableView?
    private var radialAppsEmptyLabel: NSTextField?
    private var iconCache: [String: NSImage] = [:]
    private var triggerModePopup: NSPopUpButton?
    private var positionModePopup: NSPopUpButton?
    private var launchOnReleaseCheckbox: NSButton?
    private var holdDelayField: NSTextField?
    private var backgroundWell: NSColorWell?
    private var appPicker: RadialAppPickerSheetController?

    func buildView(innerWidth: CGFloat) -> NSView {
        let shortcutHeader = SettingsUI.makeHeaderRow()
        let hotKeyRow = rowGroup.makeRow(for: .radialLauncher)
        hotKeyRow.heightAnchor.constraint(equalToConstant: 26).isActive = true

        let modeTitle = NSTextField(labelWithString: "触发方式")
        modeTitle.font = .systemFont(ofSize: 13)
        modeTitle.widthAnchor.constraint(equalToConstant: 170).isActive = true

        let modePopup = NSPopUpButton(frame: .zero, pullsDown: false)
        for mode in RadialTriggerMode.allCases {
            modePopup.addItem(withTitle: mode.title)
            modePopup.lastItem?.representedObject = mode.rawValue
        }
        selectTriggerMode(AppSettings.radialTriggerMode, in: modePopup)
        modePopup.target = self
        modePopup.action = #selector(changeTriggerMode(_:))
        modePopup.toolTip = "选择按下快捷键时圆盘的打开与收起方式"
        modePopup.widthAnchor.constraint(equalToConstant: 210).isActive = true
        triggerModePopup = modePopup

        let modeRow = NSStackView(views: [modeTitle, modePopup, SettingsUI.trailingSpacer()])
        modeRow.orientation = .horizontal
        modeRow.alignment = .centerY
        modeRow.spacing = 12
        modeRow.heightAnchor.constraint(equalToConstant: 24).isActive = true

        let launchOnReleaseSpacer = NSView()
        launchOnReleaseSpacer.translatesAutoresizingMaskIntoConstraints = false
        launchOnReleaseSpacer.widthAnchor.constraint(equalToConstant: 170).isActive = true
        launchOnReleaseSpacer.heightAnchor.constraint(equalToConstant: 1).isActive = true

        let launchCheckbox = NSButton(
            checkboxWithTitle: "松开按键直接打开指向的应用",
            target: self,
            action: #selector(toggleLaunchOnRelease(_:))
        )
        launchCheckbox.state = AppSettings.radialLaunchOnRelease ? .on : .off
        launchCheckbox.toolTip = "仅在“按住打开，松开收起”模式下生效：开启后，鼠标移到图标上无需点击，直接松开快捷键即可打开该应用；关闭时松开仅收起圆盘"
        launchCheckbox.setContentCompressionResistancePriority(.required, for: .vertical)
        launchOnReleaseCheckbox = launchCheckbox
        updateTriggerControlsEnabled()

        let launchOnReleaseRow = NSStackView(views: [launchOnReleaseSpacer, launchCheckbox, SettingsUI.trailingSpacer()])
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
        selectPositionMode(AppSettings.radialPositionMode, in: positionPopup)
        positionPopup.target = self
        positionPopup.action = #selector(changePositionMode(_:))
        positionPopup.toolTip = "选择圆盘弹出时的中心位置"
        positionPopup.widthAnchor.constraint(equalToConstant: 210).isActive = true
        positionModePopup = positionPopup

        let positionRow = NSStackView(views: [positionTitle, positionPopup, SettingsUI.trailingSpacer()])
        positionRow.orientation = .horizontal
        positionRow.alignment = .centerY
        positionRow.spacing = 12
        positionRow.heightAnchor.constraint(equalToConstant: 24).isActive = true

        let holdDelayTitle = NSTextField(labelWithString: "长按触发时间")
        holdDelayTitle.font = .systemFont(ofSize: 13)
        holdDelayTitle.widthAnchor.constraint(equalToConstant: 170).isActive = true

        let delayField = SettingsUI.makeMillisecondsField(
            value: AppSettings.radialHoldDelayMilliseconds,
            maxValue: 2000,
            delegate: self
        )
        delayField.toolTip = "单修饰键在“按住打开”模式下，按住多久后弹出圆盘（0–2000 毫秒）"
        holdDelayField = delayField

        let holdDelayRow = NSStackView(views: [
            holdDelayTitle,
            delayField,
            SettingsUI.unitLabel("毫秒"),
            SettingsUI.trailingSpacer(),
        ])
        holdDelayRow.orientation = .horizontal
        holdDelayRow.alignment = .centerY
        holdDelayRow.spacing = 8
        holdDelayRow.setCustomSpacing(12, after: holdDelayTitle)
        holdDelayRow.heightAnchor.constraint(equalToConstant: 24).isActive = true

        let bgColorTitle = NSTextField(labelWithString: "圆盘底色")
        bgColorTitle.font = .systemFont(ofSize: 13)
        bgColorTitle.widthAnchor.constraint(equalToConstant: 170).isActive = true

        let bgColorWell = SettingsUI.makeColorWell(
            color: AppSettings.radialBackgroundColor,
            target: self,
            action: #selector(backgroundColorChanged(_:)),
            toolTip: "应用圆盘的磨砂底色，支持透明度"
        )
        backgroundWell = bgColorWell

        let bgColorRow = NSStackView(views: [bgColorTitle, bgColorWell, SettingsUI.trailingSpacer()])
        bgColorRow.orientation = .horizontal
        bgColorRow.alignment = .centerY
        bgColorRow.spacing = 12
        bgColorRow.heightAnchor.constraint(equalToConstant: 24).isActive = true

        let divider = NSBox()
        divider.boxType = .separator

        let listTitle = SettingsUI.headerLabel("圆盘应用（按顺时针排列，可拖拽排序）")
        let addButton = NSButton(title: "+ 添加应用…", target: self, action: #selector(addRadialApp))
        addButton.bezelStyle = .rounded
        addButton.controlSize = .small
        addButton.toolTip = "选择一个或多个应用程序添加到圆盘"

        let titleRow = NSStackView(views: [listTitle, SettingsUI.trailingSpacer(), addButton])
        titleRow.orientation = .horizontal
        titleRow.alignment = .centerY

        let scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("RadialAppColumn"))
        column.resizingMask = .autoresizingMask

        let tableView = NSTableView()
        tableView.addTableColumn(column)
        tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        tableView.headerView = nil
        tableView.style = .plain
        tableView.backgroundColor = .clear
        tableView.rowHeight = 26
        tableView.intercellSpacing = NSSize(width: 0, height: 2)
        tableView.selectionHighlightStyle = .none
        tableView.usesAlternatingRowBackgroundColors = false
        tableView.focusRingType = .none
        tableView.dataSource = self
        tableView.delegate = self
        tableView.draggingDestinationFeedbackStyle = .regular
        tableView.registerForDraggedTypes([Self.dragPasteboardType])
        tableView.setDraggingSourceOperationMask(.move, forLocal: true)
        tableView.setDraggingSourceOperationMask([], forLocal: false)
        radialAppsTableView = tableView

        scrollView.documentView = tableView
        scrollView.setContentHuggingPriority(.defaultLow, for: .vertical)
        scrollView.setContentCompressionResistancePriority(.defaultLow, for: .vertical)

        let emptyLabel = NSTextField(labelWithString: "圆盘暂无应用，点击右上角“+ 添加应用…”选择软件。")
        emptyLabel.font = .systemFont(ofSize: 12)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(emptyLabel)
        NSLayoutConstraint.activate([
            emptyLabel.topAnchor.constraint(equalTo: scrollView.topAnchor, constant: 12),
            emptyLabel.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            emptyLabel.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
        ])
        radialAppsEmptyLabel = emptyLabel

        let hint = NSTextField(wrappingLabelWithString:
            "仅应用圆盘支持单修饰键（如 ⌥ / ⌘）触发；修改后需点击“保存”生效。")
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        hint.preferredMaxLayoutWidth = innerWidth

        let section = NSStackView(views: [
            shortcutHeader, hotKeyRow, modeRow, launchOnReleaseRow,
            positionRow, holdDelayRow, bgColorRow, divider, titleRow, scrollView, hint,
        ])
        section.orientation = .vertical
        section.alignment = .leading
        section.distribution = .fill
        section.spacing = 8
        section.setCustomSpacing(10, after: bgColorRow)
        section.setCustomSpacing(10, after: divider)

        for subview in [shortcutHeader, hotKeyRow, modeRow, launchOnReleaseRow, positionRow, holdDelayRow, bgColorRow, divider, titleRow, hint] {
            subview.setContentHuggingPriority(.defaultHigh, for: .vertical)
            subview.setContentCompressionResistancePriority(.required, for: .vertical)
        }
        for subview in [shortcutHeader, hotKeyRow, modeRow, launchOnReleaseRow, positionRow, holdDelayRow, bgColorRow, divider, titleRow, scrollView, hint] {
            subview.widthAnchor.constraint(equalTo: section.widthAnchor).isActive = true
        }

        rebuildList()
        return SettingsUI.makeTabContainer(sections: [section], width: innerWidth, fillHeight: true)
    }

    func reloadFromSaved() {
        rowGroup.reload(ids: [.radialLauncher])
        pendingRadialApps = RadialAppStore.load()
        rebuildList()
        selectTriggerMode(AppSettings.radialTriggerMode, in: triggerModePopup)
        selectPositionMode(AppSettings.radialPositionMode, in: positionModePopup)
        launchOnReleaseCheckbox?.state = AppSettings.radialLaunchOnRelease ? .on : .off
        holdDelayField?.integerValue = AppSettings.radialHoldDelayMilliseconds
        backgroundWell?.color = AppSettings.radialBackgroundColor
        updateTriggerControlsEnabled()
    }

    func applyDefaults() {
        rowGroup.applyDefaults(ids: [.radialLauncher])
        selectTriggerMode(.hold, in: triggerModePopup)
        selectPositionMode(.screenCenter, in: positionModePopup)
        launchOnReleaseCheckbox?.state = .off
        holdDelayField?.integerValue = AppSettings.defaultRadialHoldDelayMilliseconds
        backgroundWell?.color = AppSettings.defaultRadialBackgroundColor
        updateTriggerControlsEnabled()
    }

    func commitToStorage() {
        rowGroup.commit(ids: [.radialLauncher])
        RadialAppStore.save(pendingRadialApps)
        AppSettings.setRadialTriggerMode(selectedTriggerMode())
        AppSettings.setRadialPositionMode(selectedPositionMode())
        AppSettings.setRadialLaunchOnRelease(launchOnReleaseCheckbox?.state == .on)
        let holdDelay = SettingsUI.parseMilliseconds(
            from: holdDelayField,
            stored: AppSettings.radialHoldDelayMilliseconds,
            maxValue: 2000
        )
        AppSettings.setRadialHoldDelayMilliseconds(holdDelay)
        if let color = backgroundWell?.color {
            AppSettings.setRadialBackgroundColor(color)
        }
    }

    func endRecording() {
        rowGroup.endRecording()
    }

    var isRecording: Bool {
        rowGroup.isRecording
    }

    var stagedShortcuts: [StagedShortcutEntry] {
        rowGroup.stagedEntries(ids: [.radialLauncher])
    }

    func controlTextDidChange(_ obj: Notification) {
        delegate?.tabDidMarkChanged()
    }

    // MARK: - Helpers & Actions

    private func selectTriggerMode(_ mode: RadialTriggerMode, in popup: NSPopUpButton?) {
        guard let popup, let index = RadialTriggerMode.allCases.firstIndex(of: mode) else { return }
        popup.selectItem(at: index)
    }

    private func selectedTriggerMode() -> RadialTriggerMode {
        guard let raw = triggerModePopup?.selectedItem?.representedObject as? String,
              let mode = RadialTriggerMode(rawValue: raw) else {
            return .hold
        }
        return mode
    }

    private func selectPositionMode(_ mode: RadialPositionMode, in popup: NSPopUpButton?) {
        guard let popup, let index = RadialPositionMode.allCases.firstIndex(of: mode) else { return }
        popup.selectItem(at: index)
    }

    private func selectedPositionMode() -> RadialPositionMode {
        guard let raw = positionModePopup?.selectedItem?.representedObject as? String,
              let mode = RadialPositionMode(rawValue: raw) else {
            return .screenCenter
        }
        return mode
    }

    private func updateTriggerControlsEnabled() {
        triggerModePopup?.isEnabled = true
        launchOnReleaseCheckbox?.isEnabled = (selectedTriggerMode() == .hold)
    }

    private func rebuildList() {
        radialAppsEmptyLabel?.isHidden = !pendingRadialApps.isEmpty
        radialAppsTableView?.reloadData()
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        pendingRadialApps.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard pendingRadialApps.indices.contains(row) else { return nil }
        return makeRadialAppCellView(
            for: pendingRadialApps[row],
            index: row,
            total: pendingRadialApps.count
        )
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard pendingRadialApps.count > 1, pendingRadialApps.indices.contains(row) else { return nil }
        let item = NSPasteboardItem()
        item.setString(String(row), forType: Self.dragPasteboardType)
        return item
    }

    func tableView(_ tableView: NSTableView,
                   validateDrop info: NSDraggingInfo,
                   proposedRow row: Int,
                   proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        guard pendingRadialApps.count > 1,
              info.draggingSource as? NSTableView === tableView,
              let rawRow = info.draggingPasteboard.string(forType: Self.dragPasteboardType),
              let sourceRow = Int(rawRow),
              pendingRadialApps.indices.contains(sourceRow) else {
            return []
        }
        let targetDropRow = RadialAppStore.normalizedDropRow(
            sourceRow: sourceRow,
            proposedRow: row,
            isOnRow: dropOperation == .on
        )
        if dropOperation == .on || targetDropRow != row {
            tableView.setDropRow(targetDropRow, dropOperation: .above)
        }
        if targetDropRow == sourceRow || targetDropRow == sourceRow + 1 {
            return []
        }
        return .move
    }

    func tableView(_ tableView: NSTableView,
                   acceptDrop info: NSDraggingInfo,
                   row: Int,
                   dropOperation: NSTableView.DropOperation) -> Bool {
        guard info.draggingSource as? NSTableView === tableView,
              let rawRow = info.draggingPasteboard.string(forType: Self.dragPasteboardType),
              let sourceRow = Int(rawRow) else {
            return false
        }
        guard RadialAppStore.moveItem(&pendingRadialApps, from: sourceRow, toDropRow: row) else {
            return false
        }
        rebuildList()
        delegate?.tabDidMarkChanged()
        return true
    }

    private func makeRadialAppCellView(for item: RadialAppItem, index: Int, total: Int) -> NSView {
        let dragHandle = NSImageView()
        dragHandle.translatesAutoresizingMaskIntoConstraints = false
        if let handleImage = NSImage(systemSymbolName: "line.3.horizontal", accessibilityDescription: "拖动可调整顺序")?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .regular)) {
            dragHandle.image = handleImage
        }
        dragHandle.contentTintColor = .tertiaryLabelColor
        dragHandle.toolTip = "拖动可调整顺序"
        dragHandle.widthAnchor.constraint(equalToConstant: 12).isActive = true
        dragHandle.heightAnchor.constraint(equalToConstant: 12).isActive = true

        let indexLabel = NSTextField(labelWithString: "\(index + 1).")
        indexLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        indexLabel.textColor = .secondaryLabelColor
        indexLabel.alignment = .right
        indexLabel.widthAnchor.constraint(equalToConstant: 20).isActive = true

        let icon: NSImage
        if let cached = iconCache[item.appPath] {
            icon = cached
        } else {
            let loaded = NSWorkspace.shared.icon(forFile: item.appPath)
            loaded.size = NSSize(width: 18, height: 18)
            iconCache[item.appPath] = loaded
            icon = loaded
        }
        let iconView = NSImageView(image: icon)
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: 18).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 18).isActive = true

        let nameLabel = NSTextField(labelWithString: item.appName)
        nameLabel.font = .systemFont(ofSize: 13)
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.toolTip = item.appPath
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let topButton = SettingsUI.makeIconButton(
            symbolName: "arrow.up.to.line", toolTip: "移至最前",
            target: self, action: #selector(moveToTop(_:)), tag: index
        )
        topButton.isEnabled = index > 0

        let upButton = SettingsUI.makeIconButton(
            symbolName: "chevron.up", toolTip: "上移",
            target: self, action: #selector(moveUp(_:)), tag: index
        )
        upButton.isEnabled = index > 0

        let downButton = SettingsUI.makeIconButton(
            symbolName: "chevron.down", toolTip: "下移",
            target: self, action: #selector(moveDown(_:)), tag: index
        )
        downButton.isEnabled = index < total - 1

        let bottomButton = SettingsUI.makeIconButton(
            symbolName: "arrow.down.to.line", toolTip: "移至最后",
            target: self, action: #selector(moveToBottom(_:)), tag: index
        )
        bottomButton.isEnabled = index < total - 1

        let deleteButton = SettingsUI.makeIconButton(
            symbolName: "trash", toolTip: "从圆盘移除“\(item.appName)”",
            target: self, action: #selector(deleteApp(_:)), tag: index
        )

        let row = NSStackView(views: [
            dragHandle, indexLabel, iconView, nameLabel, SettingsUI.trailingSpacer(),
            topButton, upButton, downButton, bottomButton, deleteButton,
        ])
        row.translatesAutoresizingMaskIntoConstraints = false
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 6

        let cell = NSView()
        cell.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: cell.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -16),
            row.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    @objc private func changeTriggerMode(_ sender: NSPopUpButton) {
        updateTriggerControlsEnabled()
        delegate?.tabDidMarkChanged()
    }

    @objc private func changePositionMode(_ sender: NSPopUpButton) {
        delegate?.tabDidMarkChanged()
    }

    @objc private func backgroundColorChanged(_ sender: NSColorWell) {
        delegate?.tabDidMarkChanged()
    }

    @objc private func toggleLaunchOnRelease(_ sender: NSButton) {
        delegate?.tabDidMarkChanged()
    }

    @objc private func addRadialApp() {
        if isRecording {
            endRecording()
            _ = HotKeyManager.shared.applyHotKeys()
        }
        guard let window = delegate?.hostWindow, window.isVisible else {
            openFilePanel()
            return
        }
        let existingPaths = Set(pendingRadialApps.map { URL(fileURLWithPath: $0.appPath).standardizedFileURL.path })
        let picker = RadialAppPickerSheetController(
            existingPaths: existingPaths,
            onConfirm: { [weak self] chosen in
                guard let self else { return }
                self.appPicker = nil
                var added = false
                for app in chosen {
                    if self.pendingRadialApps.contains(where: { $0.appPath == app.appPath }) { continue }
                    self.pendingRadialApps.append(
                        RadialAppItem(
                            id: UUID().uuidString,
                            appName: app.appName,
                            appPath: app.appPath,
                            bundleIdentifier: app.bundleIdentifier
                        )
                    )
                    added = true
                }
                if added {
                    self.rebuildList()
                    self.delegate?.tabDidMarkChanged()
                }
            },
            onBrowseFiles: { [weak self] in
                guard let self else { return }
                self.appPicker = nil
                DispatchQueue.main.async {
                    self.openFilePanel()
                }
            }
        )
        appPicker = picker
        picker.present(on: window)
    }

    private func openFilePanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "添加"
        panel.message = "选择要添加到应用圆盘的应用程序（按住 ⌘ 或 ⇧ 可多选）"

        let handleURLs: ([URL]) -> Void = { [weak self] urls in
            guard let self else { return }
            var added = false
            for url in urls {
                let path = url.standardizedFileURL.path
                if self.pendingRadialApps.contains(where: { $0.appPath == path }) { continue }
                let appName = FileManager.default.displayName(atPath: path)
                let bundleID = Bundle(url: url)?.bundleIdentifier
                self.pendingRadialApps.append(
                    RadialAppItem(
                        id: UUID().uuidString,
                        appName: appName,
                        appPath: path,
                        bundleIdentifier: bundleID
                    )
                )
                added = true
            }
            if added {
                self.rebuildList()
                self.delegate?.tabDidMarkChanged()
            } else if urls.count == 1, let first = urls.first {
                let alert = NSAlert()
                alert.messageText = "该应用已在圆盘中"
                alert.informativeText = "“\(FileManager.default.displayName(atPath: first.path))”已经添加到应用圆盘了。"
                self.delegate?.tabPresentAlert(alert)
            }
        }

        if let window = delegate?.hostWindow, window.isVisible {
            panel.beginSheetModal(for: window) { response in
                guard response == .OK, !panel.urls.isEmpty else { return }
                handleURLs(panel.urls)
            }
        } else if panel.runModal() == .OK, !panel.urls.isEmpty {
            handleURLs(panel.urls)
        }
    }

    @objc private func moveToTop(_ sender: NSButton) {
        let index = sender.tag
        guard index > 0, pendingRadialApps.indices.contains(index) else { return }
        let item = pendingRadialApps.remove(at: index)
        pendingRadialApps.insert(item, at: 0)
        rebuildList()
        delegate?.tabDidMarkChanged()
    }

    @objc private func moveUp(_ sender: NSButton) {
        let index = sender.tag
        guard index > 0, pendingRadialApps.indices.contains(index) else { return }
        pendingRadialApps.swapAt(index, index - 1)
        rebuildList()
        delegate?.tabDidMarkChanged()
    }

    @objc private func moveDown(_ sender: NSButton) {
        let index = sender.tag
        guard index + 1 < pendingRadialApps.count, pendingRadialApps.indices.contains(index) else { return }
        pendingRadialApps.swapAt(index, index + 1)
        rebuildList()
        delegate?.tabDidMarkChanged()
    }

    @objc private func moveToBottom(_ sender: NSButton) {
        let index = sender.tag
        guard index + 1 < pendingRadialApps.count, pendingRadialApps.indices.contains(index) else { return }
        let item = pendingRadialApps.remove(at: index)
        pendingRadialApps.append(item)
        rebuildList()
        delegate?.tabDidMarkChanged()
    }

    @objc private func deleteApp(_ sender: NSButton) {
        let index = sender.tag
        guard pendingRadialApps.indices.contains(index) else { return }
        pendingRadialApps.remove(at: index)
        rebuildList()
        delegate?.tabDidMarkChanged()
    }
}
