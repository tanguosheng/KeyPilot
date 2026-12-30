import AppKit

private final class HandCursorButton: NSButton {
    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }
}

final class GeneralSettingsTab: NSObject, SettingsTabPage, NSTextFieldDelegate {
    let tabTitle = "软件设置"
    let tabSymbolName = "gearshape"
    weak var delegate: SettingsTabDelegate?

    private var toastHoldField: NSTextField?
    private var toastFadeField: NSTextField?
    private var toastCheckbox: NSButton?
    private var toastBackgroundWell: NSColorWell?
    private var toastTextWell: NSColorWell?
    private var statusIconCheckbox: NSButton?
    private var accessibilityStatusIcon: NSImageView?
    private var accessibilityStatusLabel: NSTextField?
    private var accessibilityActionButton: NSButton?
    private var automationStatusIcon: NSImageView?
    private var automationStatusLabel: NSTextField?
    private var automationActionButton: NSButton?
    private var copyEmailButton: NSButton?
    private var autoCheckUpdateCheckbox: NSButton?
    private var checkUpdateButton: NSButton?
    private var copyEmailGeneration = 0
    private var appActiveObserver: NSObjectProtocol?
    private var permissionCheckGeneration = 0
    private var lastAccessibilityTrusted: Bool?

    override init() {
        super.init()
        appActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, self.statusIconCheckbox?.window?.isVisible == true else { return }
            self.refreshPermissionStatuses()
        }
    }

    deinit {
        if let appActiveObserver {
            NotificationCenter.default.removeObserver(appActiveObserver)
        }
    }

    func buildView(innerWidth: CGFloat) -> NSView {
        let showToastCheckbox = NSButton(
            checkboxWithTitle: "显示触发提示",
            target: self,
            action: #selector(toggleToast(_:))
        )
        showToastCheckbox.state = AppSettings.showsToast ? .on : .off
        showToastCheckbox.toolTip = "快捷键触发时在屏幕中央短暂显示该快捷键"
        toastCheckbox = showToastCheckbox

        let toastHintRow = SettingsUI.makeIndentedHint(
            "按下快捷键时，在屏幕中央短暂显示当前快捷键。",
            maxWidth: innerWidth - 25
        )
        let toastSection = SettingsUI.makeSection("触发提示", rows: [
            showToastCheckbox,
            toastHintRow,
            makeToastRow(),
            makeToastColorRow(),
        ])

        let showIconCheckbox = NSButton(
            checkboxWithTitle: "在菜单栏显示图标",
            target: self,
            action: #selector(toggleStatusBarIcon(_:))
        )
        showIconCheckbox.state = AppSettings.showsStatusBarIcon ? .on : .off
        showIconCheckbox.toolTip = "关闭后可从“访达 › 应用程序”再次打开 KeyPilot 进入设置"
        statusIconCheckbox = showIconCheckbox

        let statusIconHint = SettingsUI.makeIndentedHint(
            "隐藏菜单栏图标后，从“访达 › 应用程序”打开 KeyPilot 即可再次进入此设置窗口。",
            maxWidth: innerWidth - 25
        )
        let menuBarSection = SettingsUI.makeSection("菜单栏", rows: [showIconCheckbox, statusIconHint])

        let permissionSection = makePermissionsSection()

        let divider = NSBox()
        divider.boxType = .separator

        let aboutSection = makeAboutSection()

        for section in [toastSection, menuBarSection, aboutSection] {
            if let body = section.arrangedSubviews.last as? NSStackView {
                body.spacing = 7
            }
            section.spacing = 5
        }

        let container = makeCompactTabContainer(
            sections: [toastSection, menuBarSection, permissionSection, divider, aboutSection],
            width: innerWidth
        )
        refreshPermissionStatuses()
        return container
    }

    func reloadFromSaved() {
        toastHoldField?.integerValue = AppSettings.toastHoldMilliseconds
        toastFadeField?.integerValue = AppSettings.toastFadeMilliseconds
        toastCheckbox?.state = AppSettings.showsToast ? .on : .off
        toastBackgroundWell?.color = AppSettings.toastBackgroundColor
        toastTextWell?.color = AppSettings.toastTextColor
        statusIconCheckbox?.state = AppSettings.showsStatusBarIcon ? .on : .off
        autoCheckUpdateCheckbox?.state = AppSettings.autoCheckUpdates ? .on : .off
        updateToastControlsEnabled()
        refreshPermissionStatuses()
    }

    func applyDefaults() {
        toastHoldField?.integerValue = AppSettings.defaultToastHoldMilliseconds
        toastFadeField?.integerValue = AppSettings.defaultToastFadeMilliseconds
        toastCheckbox?.state = .on
        toastBackgroundWell?.color = AppSettings.defaultToastBackgroundColor
        toastTextWell?.color = AppSettings.defaultToastTextColor
        statusIconCheckbox?.state = .on
        autoCheckUpdateCheckbox?.state = .on
        updateToastControlsEnabled()
    }

    func commitToStorage() {
        let hold = SettingsUI.parseMilliseconds(
            from: toastHoldField,
            stored: AppSettings.toastHoldMilliseconds,
            maxValue: 5000
        )
        let fade = SettingsUI.parseMilliseconds(
            from: toastFadeField,
            stored: AppSettings.toastFadeMilliseconds,
            maxValue: 5000
        )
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
        let autoCheck = autoCheckUpdateCheckbox.map { $0.state == .on } ?? AppSettings.autoCheckUpdates
        AppSettings.setAutoCheckUpdates(autoCheck)
    }

    func controlTextDidChange(_ obj: Notification) {
        delegate?.tabDidMarkChanged()
    }

    var showsStatusBarIcon: Bool {
        statusIconCheckbox.map { $0.state == .on } ?? AppSettings.showsStatusBarIcon
    }

    private func makeToastRow() -> NSStackView {
        let holdCaption = SettingsUI.settingLabel("停留")
        let holdField = SettingsUI.makeMillisecondsField(
            value: AppSettings.toastHoldMilliseconds,
            maxValue: 5000,
            delegate: self
        )
        toastHoldField = holdField
        let holdUnit = SettingsUI.unitLabel("毫秒")

        let fadeCaption = SettingsUI.settingLabel("淡出")
        let fadeField = SettingsUI.makeMillisecondsField(
            value: AppSettings.toastFadeMilliseconds,
            maxValue: 5000,
            delegate: self
        )
        toastFadeField = fadeField
        let fadeUnit = SettingsUI.unitLabel("毫秒")

        updateToastControlsEnabled()

        let row = NSStackView(views: [
            SettingsUI.indentSpacer(),
            holdCaption, holdField, holdUnit,
            SettingsUI.columnGap(),
            fadeCaption, fadeField, fadeUnit,
            SettingsUI.trailingSpacer(),
        ])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 6
        return row
    }

    private func makeToastColorRow() -> NSStackView {
        let bgCaption = SettingsUI.settingLabel("背景")
        let bgWell = SettingsUI.makeColorWell(
            color: AppSettings.toastBackgroundColor,
            target: self,
            action: #selector(colorChanged(_:)),
            toolTip: "选择提示框背景颜色"
        )
        toastBackgroundWell = bgWell

        let textCaption = SettingsUI.settingLabel("文字")
        let textWell = SettingsUI.makeColorWell(
            color: AppSettings.toastTextColor,
            target: self,
            action: #selector(colorChanged(_:)),
            toolTip: "选择提示文字颜色"
        )
        toastTextWell = textWell

        let row = NSStackView(views: [
            SettingsUI.indentSpacer(),
            bgCaption, bgWell,
            SettingsUI.colorColumnGap(),
            textCaption, textWell,
            SettingsUI.trailingSpacer(),
        ])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 6
        return row
    }

    private func updateToastControlsEnabled() {
        let enabled = toastCheckbox?.state == .on
        toastHoldField?.isEnabled = enabled
        toastFadeField?.isEnabled = enabled
        toastBackgroundWell?.isEnabled = enabled
        toastTextWell?.isEnabled = enabled
    }

    @objc private func toggleToast(_ sender: NSButton) {
        updateToastControlsEnabled()
        delegate?.tabDidMarkChanged()
    }

    @objc private func colorChanged(_ sender: NSColorWell) {
        delegate?.tabDidMarkChanged()
    }

    @objc private func toggleStatusBarIcon(_ sender: NSButton) {
        delegate?.tabDidMarkChanged()
    }

    // MARK: - Permissions Section

    private func makeCompactTabContainer(sections: [NSView], width: CGFloat) -> NSView {
        let container = NSView()
        let stack = NSStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12

        for section in sections {
            stack.addArrangedSubview(section)
            section.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }

        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 10),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            stack.widthAnchor.constraint(equalToConstant: width),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor),
        ])
        return container
    }

    private func makePermissionsSection() -> NSStackView {
        let titleLabel = SettingsUI.headerLabel("系统权限")
        let refreshButton = SettingsUI.makeIconButton(
            symbolName: "arrow.clockwise",
            toolTip: "重新检测权限状态",
            target: self,
            action: #selector(refreshPermissionsClicked),
            tag: 0
        )
        refreshButton.contentTintColor = .secondaryLabelColor
        let headerRow = NSStackView(views: [titleLabel, SettingsUI.trailingSpacer(), refreshButton])
        headerRow.orientation = .horizontal
        headerRow.alignment = .centerY

        let (accessibilityRow, accIcon, accLabel, accButton) = makePermissionRow(
            title: "辅助功能",
            toolTip: "用于窗口控制、最小化恢复及单修饰键长按唤出应用圆盘",
            action: #selector(openAccessibilitySettings)
        )
        accessibilityStatusIcon = accIcon
        accessibilityStatusLabel = accLabel
        accessibilityActionButton = accButton

        let (automationRow, autoIcon, autoLabel, autoButton) = makePermissionRow(
            title: "自动化（访达）",
            toolTip: "用于通过快捷键每次新开一个访达窗口",
            action: #selector(openAutomationSettings)
        )
        automationStatusIcon = autoIcon
        automationStatusLabel = autoLabel
        automationActionButton = autoButton

        let body = NSStackView(views: [accessibilityRow, automationRow])
        body.orientation = .vertical
        body.alignment = .leading
        body.spacing = 6
        accessibilityRow.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true
        automationRow.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true

        let section = NSStackView(views: [headerRow, body])
        section.orientation = .vertical
        section.alignment = .leading
        section.spacing = 5
        headerRow.widthAnchor.constraint(equalTo: section.widthAnchor).isActive = true
        body.widthAnchor.constraint(equalTo: section.widthAnchor).isActive = true
        return section
    }

    private func makePermissionRow(
        title: String,
        toolTip: String,
        action: Selector
    ) -> (row: NSStackView, icon: NSImageView, label: NSTextField, button: NSButton) {
        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .systemFont(ofSize: 13)
        titleLabel.toolTip = toolTip
        titleLabel.widthAnchor.constraint(equalToConstant: 112).isActive = true

        let statusIcon = NSImageView()
        statusIcon.translatesAutoresizingMaskIntoConstraints = false
        statusIcon.widthAnchor.constraint(equalToConstant: 14).isActive = true
        statusIcon.heightAnchor.constraint(equalToConstant: 14).isActive = true

        let statusLabel = NSTextField(labelWithString: "")
        statusLabel.font = .systemFont(ofSize: 12)

        let actionButton = NSButton(title: "前往设置", target: self, action: action)
        actionButton.bezelStyle = .rounded
        actionButton.controlSize = .small
        actionButton.toolTip = "打开系统设置对应隐私页面进行授权"

        let row = NSStackView(views: [
            titleLabel,
            statusIcon,
            statusLabel,
            SettingsUI.trailingSpacer(),
            actionButton,
        ])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 6
        row.heightAnchor.constraint(equalToConstant: 22).isActive = true
        return (row, statusIcon, statusLabel, actionButton)
    }

    func refreshPermissionStatuses() {
        let accessibilityTrusted = PermissionService.isAccessibilityTrusted(prompt: false)
        applyPermissionRowState(
            authorized: accessibilityTrusted,
            unauthorizedTooltip: "未获得辅助功能权限，请前往系统设置勾选 KeyPilot（重签或更新后需重新勾选）",
            iconView: accessibilityStatusIcon,
            statusLabel: accessibilityStatusLabel,
            actionButton: accessibilityActionButton
        )
        if lastAccessibilityTrusted == false && accessibilityTrusted && !HotKeyManager.shared.isPaused {
            _ = HotKeyManager.shared.applyHotKeys()
        }
        lastAccessibilityTrusted = accessibilityTrusted

        permissionCheckGeneration += 1
        let generation = permissionCheckGeneration
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let status = PermissionService.finderAutomationStatus(askUserIfNeeded: false)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.permissionCheckGeneration == generation else { return }
                let unauthorizedTooltip: String
                if status == .denied {
                    unauthorizedTooltip = "已被系统拒绝，请前往系统设置勾选 KeyPilot 下的“访达”"
                } else {
                    unauthorizedTooltip = "尚未授权或签名变更后需重新勾选，请前往系统设置确认"
                }
                self.applyPermissionRowState(
                    authorized: status.isAuthorized,
                    unauthorizedTooltip: unauthorizedTooltip,
                    iconView: self.automationStatusIcon,
                    statusLabel: self.automationStatusLabel,
                    actionButton: self.automationActionButton
                )
            }
        }
    }

    private func applyPermissionRowState(
        authorized: Bool,
        unauthorizedTooltip: String,
        iconView: NSImageView?,
        statusLabel: NSTextField?,
        actionButton: NSButton?
    ) {
        let symbolName = authorized ? "checkmark.circle.fill" : "exclamationmark.circle.fill"
        if let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: authorized ? "已授权" : "未授权")?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .medium)) {
            iconView?.image = symbol
        }
        iconView?.contentTintColor = authorized ? .systemGreen : .systemOrange
        statusLabel?.stringValue = authorized ? "已授权" : "未授权"
        statusLabel?.textColor = authorized ? .secondaryLabelColor : .systemOrange
        statusLabel?.toolTip = authorized ? nil : unauthorizedTooltip
        actionButton?.isHidden = authorized
    }

    @objc private func refreshPermissionsClicked() {
        refreshPermissionStatuses()
    }

    @objc private func openAccessibilitySettings() {
        PermissionService.openAccessibilitySettings()
    }

    @objc private func openAutomationSettings() {
        automationActionButton?.isEnabled = false
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let status = PermissionService.finderAutomationStatus(askUserIfNeeded: true)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.automationActionButton?.isEnabled = true
                self.refreshPermissionStatuses()
                if !status.isAuthorized {
                    PermissionService.openAutomationSettings()
                }
            }
        }
    }

    // MARK: - About Section

    private func makeAboutSection() -> NSStackView {
        let iconImage = Bundle.main.image(forResource: "AppIcon")
            ?? NSApp.applicationIconImage
            ?? NSImage(systemSymbolName: "command", accessibilityDescription: AppMetadata.appName)
            ?? NSImage()
        let iconView = NSImageView(image: iconImage)
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: 44).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 44).isActive = true

        let appNameLabel = NSTextField(labelWithString: AppMetadata.appName)
        appNameLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        appNameLabel.textColor = .labelColor

        let versionLabel = NSTextField(labelWithString: "v\(AppMetadata.versionString)")
        versionLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        versionLabel.textColor = .secondaryLabelColor

        let nameRow = NSStackView(views: [appNameLabel, versionLabel, SettingsUI.trailingSpacer()])
        nameRow.orientation = .horizontal
        nameRow.alignment = .firstBaseline
        nameRow.spacing = 6

        let authorLabel = NSTextField(
            labelWithString: "作者：\(AppMetadata.authorName) · \(AppMetadata.licenseName)"
        )
        authorLabel.font = .systemFont(ofSize: 12)
        authorLabel.textColor = .secondaryLabelColor

        let emailPrefix = NSTextField(labelWithString: "联系邮箱：")
        emailPrefix.font = .systemFont(ofSize: 12)
        emailPrefix.textColor = .secondaryLabelColor

        let emailButton = HandCursorButton(
            title: AppMetadata.contactEmail,
            target: self,
            action: #selector(openMailto)
        )
        emailButton.isBordered = false
        emailButton.toolTip = "使用默认邮件客户端联系作者"
        emailButton.attributedTitle = NSAttributedString(
            string: AppMetadata.contactEmail,
            attributes: [
                .font: NSFont.systemFont(ofSize: 12),
                .foregroundColor: NSColor.linkColor,
            ]
        )

        let copyButton = SettingsUI.makeIconButton(
            symbolName: "doc.on.doc",
            toolTip: "复制邮箱地址",
            target: self,
            action: #selector(copyContactEmail),
            tag: 0
        )
        copyButton.contentTintColor = .secondaryLabelColor
        copyEmailButton = copyButton

        let emailRow = NSStackView(views: [emailPrefix, emailButton, copyButton, SettingsUI.trailingSpacer()])
        emailRow.orientation = .horizontal
        emailRow.alignment = .centerY
        emailRow.spacing = 4
        emailRow.setCustomSpacing(0, after: emailPrefix)

        let metaColumn = NSStackView(views: [nameRow, authorLabel, emailRow])
        metaColumn.orientation = .vertical
        metaColumn.alignment = .leading
        metaColumn.spacing = 3

        let infoRow = NSStackView(views: [iconView, metaColumn])
        infoRow.orientation = .horizontal
        infoRow.alignment = .centerY
        infoRow.spacing = 12

        let repoButton = makeLinkButton(
            title: "GitHub 仓库",
            toolTip: "在浏览器中打开 KeyPilot 开源仓库",
            action: #selector(openGitHubRepo)
        )
        let issuesButton = makeLinkButton(
            title: "反馈问题",
            toolTip: "前往 GitHub Issues 提交 Bug 或功能建议",
            action: #selector(openGitHubIssues)
        )

        let actionsRow = NSStackView(views: [repoButton, issuesButton, SettingsUI.trailingSpacer()])
        actionsRow.orientation = .horizontal
        actionsRow.alignment = .centerY
        actionsRow.spacing = 8

        let autoCheckCheckbox = NSButton(
            checkboxWithTitle: "自动检查更新",
            target: self,
            action: #selector(toggleAutoCheckUpdates(_:))
        )
        autoCheckCheckbox.state = AppSettings.autoCheckUpdates ? .on : .off
        autoCheckCheckbox.toolTip = "启动后及之后每 24 小时自动检查 GitHub Releases，发现新版本时提醒"
        autoCheckUpdateCheckbox = autoCheckCheckbox

        let checkButton = NSButton(title: "检查更新", target: self, action: #selector(checkForUpdatesClicked))
        checkButton.bezelStyle = .rounded
        checkButton.controlSize = .small
        checkButton.toolTip = "立即检查是否有新版本"
        checkUpdateButton = checkButton

        let updateRow = NSStackView(views: [autoCheckCheckbox, SettingsUI.trailingSpacer(), checkButton])
        updateRow.orientation = .horizontal
        updateRow.alignment = .centerY
        updateRow.spacing = 8

        return SettingsUI.makeSection("关于", rows: [infoRow, updateRow, actionsRow])
    }

    @objc private func toggleAutoCheckUpdates(_ sender: NSButton) {
        delegate?.tabDidMarkChanged()
    }

    @objc private func checkForUpdatesClicked() {
        guard let button = checkUpdateButton, button.isEnabled else { return }
        button.isEnabled = false
        button.title = "检查中…"
        UpdateController.shared.checkManually(presentingWindow: button.window) { [weak button] in
            button?.title = "检查更新"
            button?.isEnabled = true
        }
    }

    private func makeLinkButton(title: String, toolTip: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.toolTip = toolTip
        return button
    }

    @objc private func openGitHubRepo() {
        if let url = AppMetadata.githubRepoURL {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func openGitHubIssues() {
        if let url = AppMetadata.githubIssuesURL {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func openMailto() {
        if let url = AppMetadata.mailtoURL {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func copyContactEmail() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(AppMetadata.contactEmail, forType: .string)

        guard let button = copyEmailButton else { return }
        copyEmailGeneration += 1
        let generation = copyEmailGeneration

        if let check = NSImage(systemSymbolName: "checkmark", accessibilityDescription: "已复制")?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .semibold)) {
            button.image = check
            button.contentTintColor = .systemGreen
        }
        button.toolTip = "已复制邮箱地址"

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self, weak button] in
            guard let self, let button, self.copyEmailGeneration == generation else { return }
            if let doc = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: "复制邮箱地址")?
                .withSymbolConfiguration(.init(pointSize: 11, weight: .medium)) {
                button.image = doc
            }
            button.contentTintColor = .secondaryLabelColor
            button.toolTip = "复制邮箱地址"
        }
    }
}
