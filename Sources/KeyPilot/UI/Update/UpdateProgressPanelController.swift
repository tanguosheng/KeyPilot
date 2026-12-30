import AppKit

final class UpdateProgressPanelController: NSObject {
    private let panel: NSPanel
    private let statusLabel: NSTextField
    private let spinner: NSProgressIndicator
    private let cancelButton: NSButton
    private let version: String
    private let onCancel: () -> Void

    init(version: String, onCancel: @escaping () -> Void) {
        self.version = version
        self.onCancel = onCancel

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 104),
            styleMask: [.titled],
            backing: .buffered,
            defer: true
        )
        panel.title = "软件更新"
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        self.panel = panel

        let spinner = NSProgressIndicator()
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isIndeterminate = true
        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.widthAnchor.constraint(equalToConstant: 16).isActive = true
        spinner.heightAnchor.constraint(equalToConstant: 16).isActive = true
        self.spinner = spinner

        let statusLabel = NSTextField(labelWithString: "正在准备更新…")
        statusLabel.font = .systemFont(ofSize: 13)
        statusLabel.lineBreakMode = .byTruncatingMiddle
        self.statusLabel = statusLabel

        let cancelButton = NSButton(title: "取消", target: nil, action: nil)
        cancelButton.bezelStyle = .rounded
        cancelButton.keyEquivalent = "\u{1b}"
        self.cancelButton = cancelButton

        super.init()

        cancelButton.target = self
        cancelButton.action = #selector(cancelClicked)

        let statusRow = NSStackView(views: [spinner, statusLabel])
        statusRow.orientation = .horizontal
        statusRow.alignment = .centerY
        statusRow.spacing = 10

        let buttonRow = NSStackView(views: [SettingsUI.trailingSpacer(), cancelButton])
        buttonRow.orientation = .horizontal
        buttonRow.alignment = .centerY

        let stack = NSStackView(views: [statusRow, buttonRow])
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14

        guard let content = panel.contentView else { return }
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 18),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            statusRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            buttonRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
    }

    func show() {
        statusLabel.stringValue = "正在准备更新…"
        cancelButton.isEnabled = true
        spinner.startAnimation(nil)
        panel.center()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func update(phase: UpdateInstallPhase) {
        switch phase {
        case .fetchingChecksums:
            statusLabel.stringValue = "正在获取校验信息…"
        case .downloading:
            statusLabel.stringValue = "正在下载 KeyPilot v\(version)…"
        case .verifying:
            statusLabel.stringValue = "正在校验安装包…"
        case .installing:
            statusLabel.stringValue = "正在等待管理员授权并安装更新…"
            cancelButton.isEnabled = false
        }
    }

    func close() {
        spinner.stopAnimation(nil)
        panel.orderOut(nil)
        panel.close()
    }

    @objc private func cancelClicked() {
        cancelButton.isEnabled = false
        onCancel()
    }
}
