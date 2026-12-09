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
    private var copyEmailButton: NSButton?
    private var copyEmailGeneration = 0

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

        let divider = NSBox()
        divider.boxType = .separator

        let aboutSection = makeAboutSection()

        return SettingsUI.makeTabContainer(
            sections: [toastSection, menuBarSection, divider, aboutSection],
            width: innerWidth
        )
    }

    func reloadFromSaved() {
        toastHoldField?.integerValue = AppSettings.toastHoldMilliseconds
        toastFadeField?.integerValue = AppSettings.toastFadeMilliseconds
        toastCheckbox?.state = AppSettings.showsToast ? .on : .off
        toastBackgroundWell?.color = AppSettings.toastBackgroundColor
        toastTextWell?.color = AppSettings.toastTextColor
        statusIconCheckbox?.state = AppSettings.showsStatusBarIcon ? .on : .off
        updateToastControlsEnabled()
    }

    func applyDefaults() {
        toastHoldField?.integerValue = AppSettings.defaultToastHoldMilliseconds
        toastFadeField?.integerValue = AppSettings.defaultToastFadeMilliseconds
        toastCheckbox?.state = .on
        toastBackgroundWell?.color = AppSettings.defaultToastBackgroundColor
        toastTextWell?.color = AppSettings.defaultToastTextColor
        statusIconCheckbox?.state = .on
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

        return SettingsUI.makeSection("关于", rows: [infoRow, actionsRow])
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
