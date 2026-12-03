import AppKit

/// Helper for tabs that contain built-in `HotKeyID` rows.
final class BuiltInHotKeyRowGroup: NSObject {
    private(set) var recorders: [HotKeyID: ShortcutRecorderView] = [:]
    private(set) var switches: [HotKeyID: NSSwitch] = [:]
    weak var delegate: SettingsTabDelegate?

    func makeRow(for id: HotKeyID) -> NSStackView {
        let name = NSTextField(labelWithString: id.title)
        name.font = .systemFont(ofSize: 13)
        name.widthAnchor.constraint(equalToConstant: 170).isActive = true

        let recorder = ShortcutRecorderView(
            keyCode: HotKeySettings.keyCode(id),
            modifiers: HotKeySettings.modifiers(id)
        )
        recorder.isFunctionEnabled = HotKeySettings.isEnabled(id)
        if id == .radialLauncher {
            recorder.allowsModifierOnly = true
            recorder.toolTip = "点击后按下组合键，或单按 ⌘ / ⌥ / ⌃ / ⇧ 作为长按触发键"
        } else {
            recorder.toolTip = "点击后按下新的快捷键"
        }
        recorder.onBeginRecording = {
            HotKeyManager.shared.unregisterAll()
        }
        recorder.onCommit = { [weak self] keyCode, modifiers in
            self?.delegate?.tabDidCommitBuiltInShortcut(for: id, keyCode: keyCode, modifiers: modifiers) ?? false
        }
        recorder.onCancel = {
            _ = HotKeyManager.shared.applyHotKeys()
        }
        recorder.widthAnchor.constraint(equalToConstant: 170).isActive = true
        recorder.heightAnchor.constraint(equalToConstant: 26).isActive = true

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let toggle = NSSwitch()
        toggle.controlSize = .small
        toggle.target = self
        toggle.action = #selector(toggleEnabled(_:))
        toggle.tag = Int(id.rawValue)
        toggle.state = HotKeySettings.isEnabled(id) ? .on : .off
        toggle.toolTip = "启用或停用“\(id.title)”"
        toggle.setAccessibilityLabel("启用\(id.title)")

        recorders[id] = recorder
        switches[id] = toggle

        let row = NSStackView(views: [name, recorder, spacer, toggle])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 12
        return row
    }

    func reload(ids: [HotKeyID]) {
        for id in ids {
            recorders[id]?.isFunctionEnabled = HotKeySettings.isEnabled(id)
            recorders[id]?.keyCode = HotKeySettings.keyCode(id)
            recorders[id]?.modifiers = HotKeySettings.modifiers(id)
            switches[id]?.state = HotKeySettings.isEnabled(id) ? .on : .off
        }
    }

    func applyDefaults(ids: [HotKeyID]) {
        for id in ids {
            recorders[id]?.isFunctionEnabled = id.defaultEnabled
            recorders[id]?.keyCode = id.defaultKeyCode
            recorders[id]?.modifiers = id.defaultModifiers
            switches[id]?.state = id.defaultEnabled ? .on : .off
        }
    }

    func commit(ids: [HotKeyID]) {
        for id in ids {
            HotKeySettings.setEnabled(switches[id]?.state == .on, for: id)
            if let recorder = recorders[id] {
                HotKeySettings.setShortcut(
                    keyCode: recorder.keyCode,
                    modifiers: recorder.modifiers,
                    for: id
                )
            }
        }
    }

    func endRecording() {
        for recorder in recorders.values {
            recorder.endRecording()
        }
    }

    var isRecording: Bool {
        recorders.values.contains { $0.isRecording }
    }

    func stagedEntries(ids: [HotKeyID]) -> [StagedShortcutEntry] {
        ids.compactMap { id in
            guard let recorder = recorders[id] else { return nil }
            return StagedShortcutEntry(
                id: "builtin-\(id.rawValue)",
                title: id.title,
                keyCode: recorder.keyCode,
                modifiers: recorder.modifiers,
                isEnabled: switches[id]?.state == .on
            )
        }
    }

    @objc private func toggleEnabled(_ sender: NSSwitch) {
        guard let id = HotKeyID(rawValue: UInt32(sender.tag)) else { return }
        delegate?.tabWillToggleBuiltInHotKey()
        recorders[id]?.isFunctionEnabled = sender.state == .on
        _ = HotKeyManager.shared.applyHotKeys()
        delegate?.tabDidMarkChanged()
    }
}
