import AppKit

final class UpdateController {
    static let shared = UpdateController()

    private static let autoCheckInterval: TimeInterval = 24 * 60 * 60
    private static let initialCheckDelay: TimeInterval = 8

    private var checkTimer: Timer?
    private var didScheduleInitialCheck = false
    private var availableRelease: UpdateRelease?
    private var promptedVersionThisSession: String?
    private var pendingManualChecks = 0
    private var pendingCheckCompletions: [(UpdateCheckOutcome) -> Void] = []
    private var progressPanel: UpdateProgressPanelController?

    private init() {}

    /// Version offered in the status bar menu; hidden when skipped or none.
    var availableVersion: String? {
        guard let release = availableRelease, release.version != AppSettings.skippedUpdateVersion else {
            return nil
        }
        return release.version
    }

    // MARK: - Scheduling

    func start() {
        UpdateService.shared.cleanupTempDirectories()
        scheduleAutoCheckIfNeeded()
    }

    func settingsDidChange() {
        scheduleAutoCheckIfNeeded()
    }

    private func scheduleAutoCheckIfNeeded() {
        checkTimer?.invalidate()
        checkTimer = nil
        guard AppSettings.autoCheckUpdates else { return }

        let timer = Timer(timeInterval: Self.autoCheckInterval, repeats: true) { [weak self] _ in
            self?.performAutoCheck()
        }
        RunLoop.main.add(timer, forMode: .common)
        checkTimer = timer

        if !didScheduleInitialCheck {
            didScheduleInitialCheck = true
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.initialCheckDelay) { [weak self] in
                self?.performAutoCheck()
            }
        }
    }

    // MARK: - Checking

    private func performCheck(completion: @escaping (UpdateCheckOutcome) -> Void) {
        pendingCheckCompletions.append(completion)
        guard pendingCheckCompletions.count == 1 else { return }
        UpdateService.shared.checkForUpdates { [weak self] outcome in
            guard let self else { return }
            let completions = self.pendingCheckCompletions
            self.pendingCheckCompletions.removeAll()
            for callback in completions {
                callback(outcome)
            }
        }
    }

    private func performAutoCheck() {
        guard AppSettings.autoCheckUpdates else { return }
        performCheck { [weak self] outcome in
            guard let self else { return }
            guard case .available(let release) = outcome else { return }
            self.availableRelease = release
            guard self.pendingManualChecks == 0 else { return }
            guard release.version != AppSettings.skippedUpdateVersion,
                  self.promptedVersionThisSession != release.version else { return }
            self.promptedVersionThisSession = release.version
            self.presentUpdateAlert(for: release, presentingWindow: nil)
        }
    }

    func checkManually(presentingWindow: NSWindow?, completion: @escaping () -> Void) {
        pendingManualChecks += 1
        performCheck { [weak self] outcome in
            guard let self else {
                completion()
                return
            }
            self.pendingManualChecks = max(0, self.pendingManualChecks - 1)
            completion()
            self.handleManualCheckOutcome(outcome, presentingWindow: presentingWindow)
        }
    }

    private func handleManualCheckOutcome(_ outcome: UpdateCheckOutcome, presentingWindow: NSWindow?) {
        switch outcome {
        case .failed(let message):
            presentSimpleAlert(title: "检查更新失败", message: message, presentingWindow: presentingWindow)
        case .upToDate(let currentVersion):
            availableRelease = nil
            let alert = NSAlert()
            alert.messageText = "当前已是最新版本"
            alert.informativeText = "KeyPilot v\(currentVersion) 已是最新版本。"
            alert.addButton(withTitle: "好")
            present(alert, in: presentingWindow)
        case .available(let release):
            availableRelease = release
            promptedVersionThisSession = release.version
            presentUpdateAlert(for: release, presentingWindow: presentingWindow)
        }
    }

    func presentAvailableUpdateFromStatusBar() {
        if let release = availableRelease, release.version != AppSettings.skippedUpdateVersion {
            NSApp.activate(ignoringOtherApps: true)
            presentUpdateAlert(for: release, presentingWindow: nil)
        } else {
            checkManually(presentingWindow: nil, completion: {})
        }
    }

    // MARK: - Alerts

    private static let alertContentWidth: CGFloat = 400
    private static let alertNotesMaxLines = 5
    private static let alertNotesMaxCharacters = 320

    private func presentUpdateAlert(for release: UpdateRelease, presentingWindow: NSWindow?) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "发现新版本 v\(release.version)"

        let notes = UpdateRelease.summarizedNotes(release.notes)
        let footer = "当前版本 v\(AppMetadata.versionString)。更新需要输入管理员密码；安装完成后需在「系统设置 › 隐私与安全性」中重新授予辅助功能与访达自动化权限。"
        alert.accessoryView = makeUpdateDetailsView(release: release, notes: notes, footer: footer)

        alert.addButton(withTitle: release.pkgURL != nil ? "立即更新" : "打开发布页面")
        alert.addButton(withTitle: "稍后提醒")
        alert.addButton(withTitle: "跳过此版本")

        let handle: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            switch response {
            case .alertFirstButtonReturn:
                if release.pkgURL != nil {
                    self?.beginInstall(release)
                } else if let url = release.releasePageURL {
                    NSWorkspace.shared.open(url)
                }
            case .alertThirdButtonReturn:
                AppSettings.setSkippedUpdateVersion(release.version)
            default:
                break
            }
        }
        if let window = presentingWindow, window.isVisible {
            alert.beginSheetModal(for: window, completionHandler: handle)
        } else {
            handle(alert.runModal())
        }
    }

    private func makeUpdateDetailsView(release: UpdateRelease, notes: String, footer: String) -> NSView {
        let width = Self.alertContentWidth
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping

        let footerText = NSAttributedString(
            string: footer,
            attributes: [
                .font: NSFont.systemFont(ofSize: 12),
                .foregroundColor: NSColor.secondaryLabelColor,
                .paragraphStyle: paragraph,
            ]
        )
        let footerHeight = textHeight(of: footerText, width: width)
        let footerLabel = makeWrappingLabel(footerText, width: width, height: footerHeight)
        footerLabel.frame.origin = .zero

        let abridged = abridgedNotes(notes)
        var notesLabel: NSTextField?
        var notesHeight: CGFloat = 0
        if !abridged.text.isEmpty {
            let notesText = NSAttributedString(
                string: abridged.text,
                attributes: [
                    .font: NSFont.systemFont(ofSize: 12),
                    .foregroundColor: NSColor.labelColor,
                    .paragraphStyle: paragraph,
                ]
            )
            notesHeight = textHeight(of: notesText, width: width)
            notesLabel = makeWrappingLabel(notesText, width: width, height: notesHeight)
        }

        var linkButton: UpdateDetailsLinkButton?
        if abridged.isTruncated, let url = release.releasePageURL {
            linkButton = UpdateDetailsLinkButton(title: "查看完整更新说明") {
                NSWorkspace.shared.open(url)
            }
        }

        var y: CGFloat = footerHeight
        if let linkButton {
            y += 10
            linkButton.frame.origin = NSPoint(x: 0, y: y)
            y += linkButton.frame.height
        }
        if let notesLabel {
            y += linkButton == nil ? 10 : 2
            notesLabel.frame.origin = NSPoint(x: 0, y: y)
            y += notesHeight
        }

        let container = NSView(frame: NSRect(x: 0, y: 0, width: width, height: y))
        container.addSubview(footerLabel)
        if let linkButton {
            container.addSubview(linkButton)
        }
        if let notesLabel {
            container.addSubview(notesLabel)
        }
        return container
    }

    private func textHeight(of text: NSAttributedString, width: CGFloat) -> CGFloat {
        let rect = text.boundingRect(
            with: NSSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        return ceil(rect.height) + 2
    }

    private func makeWrappingLabel(_ text: NSAttributedString, width: CGFloat, height: CGFloat) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text.string)
        label.attributedStringValue = text
        label.maximumNumberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        label.preferredMaxLayoutWidth = width
        label.frame = NSRect(x: 0, y: 0, width: width, height: height)
        return label
    }

    private func abridgedNotes(_ notes: String) -> (text: String, isTruncated: Bool) {
        let lines = notes
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map(String.init)
        guard !lines.isEmpty else { return ("", false) }

        var kept: [String] = []
        var used = 0
        var isTruncated = false

        for line in lines {
            if kept.count >= Self.alertNotesMaxLines || used >= Self.alertNotesMaxCharacters {
                isTruncated = true
                break
            }
            if used + line.count > Self.alertNotesMaxCharacters {
                let remaining = Self.alertNotesMaxCharacters - used
                if remaining > 1 {
                    kept.append(String(line.prefix(remaining - 1)) + "…")
                }
                isTruncated = true
                break
            }
            kept.append(line)
            used += line.count
        }
        if kept.count < lines.count {
            isTruncated = true
        }
        var text = kept.joined(separator: "\n")
        if isTruncated && !text.hasSuffix("…") {
            text += "…"
        }
        return (text, isTruncated)
    }

    private final class UpdateDetailsLinkButton: NSButton {
        private var onClick: (() -> Void)?

        convenience init(title: String, onClick: @escaping () -> Void) {
            self.init(frame: .zero)
            self.onClick = onClick
            isBordered = false
            setButtonType(.momentaryChange)
            let attributedTitle = NSAttributedString(
                string: title,
                attributes: [
                    .font: NSFont.systemFont(ofSize: 12),
                    .foregroundColor: NSColor.linkColor,
                ]
            )
            self.attributedTitle = attributedTitle
            sizeToFit()
            let size = attributedTitle.size()
            frame = NSRect(x: 0, y: 0, width: ceil(size.width) + 2, height: ceil(size.height) + 2)
            target = self
            action = #selector(clicked)
        }

        @objc private func clicked() {
            onClick?()
        }
    }

    private func presentSimpleAlert(title: String, message: String, presentingWindow: NSWindow?) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "好")
        present(alert, in: presentingWindow)
    }

    private func present(_ alert: NSAlert, in window: NSWindow?) {
        if let window, window.isVisible {
            alert.beginSheetModal(for: window, completionHandler: nil)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    // MARK: - Installing

    private func beginInstall(_ release: UpdateRelease) {
        let panel = UpdateProgressPanelController(
            version: release.version,
            onCancel: { [weak self] in
                UpdateService.shared.cancelInstall()
                self?.dismissProgressPanel()
            }
        )
        progressPanel = panel
        panel.show()

        UpdateService.shared.downloadAndInstall(release, status: { [weak panel] phase in
            panel?.update(phase: phase)
        }, completion: { [weak self] outcome in
            guard let self else { return }
            self.dismissProgressPanel()
            self.handleInstallOutcome(outcome)
        })
    }

    private func dismissProgressPanel() {
        progressPanel?.close()
        progressPanel = nil
    }

    private func handleInstallOutcome(_ outcome: UpdateInstallOutcome) {
        switch outcome {
        case .installed:
            // Reached only if the running instance was not replaced by postinstall
            // (e.g. launched from dist/ instead of /Applications); relaunch installed copy.
            let helper = Process()
            helper.executableURL = URL(fileURLWithPath: "/bin/sh")
            helper.arguments = ["-c", "sleep 1; /usr/bin/open -g -a /Applications/KeyPilot.app"]
            _ = try? helper.run()
            NSApp.terminate(nil)
        case .cancelled:
            break
        case .failed(let message):
            presentSimpleAlert(title: "更新失败", message: message, presentingWindow: nil)
        }
    }
}
