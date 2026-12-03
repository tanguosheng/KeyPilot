import AppKit

final class GeneralSettingsTab: NSObject, SettingsTabPage, NSTextFieldDelegate {
    let tabTitle = "软件设置"
    weak var delegate: SettingsTabDelegate?

    private var toastHoldField: NSTextField?
    private var toastFadeField: NSTextField?
    private var toastCheckbox: NSButton?
    private var toastBackgroundWell: NSColorWell?
    private var toastTextWell: NSColorWell?
    private var statusIconCheckbox: NSButton?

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

        return SettingsUI.makeTabContainer(sections: [toastSection, menuBarSection], width: innerWidth)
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
}
