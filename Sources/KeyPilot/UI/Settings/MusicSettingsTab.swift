import AppKit

final class MusicSettingsTab: SettingsTabPage {
    let tabTitle = "音乐控制"
    let tabSymbolName = "music.note"
    weak var delegate: SettingsTabDelegate? {
        didSet { rowGroup.delegate = delegate }
    }

    private let rowGroup = BuiltInHotKeyRowGroup()

    func buildView(innerWidth: CGFloat) -> NSView {
        var rows: [NSView] = [SettingsUI.makeHeaderRow()]
        rows.append(contentsOf: HotKeyID.musicCases.map { rowGroup.makeRow(for: $0) })

        let hint = NSTextField(wrappingLabelWithString:
            "全局生效，通过系统媒体键控制当前活跃的音乐软件（Apple Music、网易云音乐、QQ音乐、Spotify 等）。")
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        hint.preferredMaxLayoutWidth = innerWidth
        rows.append(hint)

        let section = SettingsUI.makeSection("音乐快捷键", rows: rows)
        return SettingsUI.makeTabContainer(sections: [section], width: innerWidth)
    }

    func reloadFromSaved() {
        rowGroup.reload(ids: HotKeyID.musicCases)
    }

    func applyDefaults() {
        rowGroup.applyDefaults(ids: HotKeyID.musicCases)
    }

    func commitToStorage() {
        rowGroup.commit(ids: HotKeyID.musicCases)
    }

    func endRecording() {
        rowGroup.endRecording()
    }

    var isRecording: Bool {
        rowGroup.isRecording
    }

    var stagedShortcuts: [StagedShortcutEntry] {
        rowGroup.stagedEntries(ids: HotKeyID.musicCases)
    }
}
