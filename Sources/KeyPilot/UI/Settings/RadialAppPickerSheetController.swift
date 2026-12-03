import AppKit

struct DiscoveredApp {
    let appName: String
    let appPath: String
    let bundleIdentifier: String?
    let isAlreadyAdded: Bool
}

final class RadialAppPickerSheetController: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    private let sheetWindow: NSWindow
    private let searchField = NSSearchField()
    private let tableView = NSTableView()
    private let countLabel = NSTextField(labelWithString: "")
    private let addButton: NSButton

    private let allApps: [DiscoveredApp]
    private var filteredApps: [DiscoveredApp] = []
    private var selectedPaths: Set<String> = []
    private var iconCache: [String: NSImage] = [:]

    private let onConfirm: ([DiscoveredApp]) -> Void
    private let onBrowseFiles: () -> Void
    private weak var parentWindow: NSWindow?

    init(existingPaths: Set<String>,
         onConfirm: @escaping ([DiscoveredApp]) -> Void,
         onBrowseFiles: @escaping () -> Void) {
        self.allApps = Self.discoverInstalledApps(existingPaths: existingPaths)
        self.filteredApps = self.allApps
        self.onConfirm = onConfirm
        self.onBrowseFiles = onBrowseFiles

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 460),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.title = "添加圆盘应用"
        self.sheetWindow = window
        self.addButton = NSButton(title: "添加", target: nil, action: nil)
        super.init()

        addButton.target = self
        addButton.action = #selector(confirmSelection)
        addButton.bezelStyle = .rounded
        addButton.keyEquivalent = "\r"
        addButton.isEnabled = false

        buildUI()
        updateCountLabel()
    }

    func present(on parent: NSWindow) {
        parentWindow = parent
        parent.beginSheet(sheetWindow, completionHandler: nil)
        sheetWindow.makeFirstResponder(searchField)
    }

    private func buildUI() {
        guard let content = sheetWindow.contentView else { return }

        let titleLabel = NSTextField(labelWithString: "勾选要添加到应用圆盘的应用（可多选）")
        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        searchField.placeholderString = "搜索应用名称…"
        searchField.delegate = self
        searchField.translatesAutoresizingMaskIntoConstraints = false

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("AppColumn"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.rowHeight = 32
        tableView.selectionHighlightStyle = .none
        tableView.usesAlternatingRowBackgroundColors = false
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.action = #selector(tableRowClicked)

        let scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.borderType = .bezelBorder
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.documentView = tableView

        let browseButton = NSButton(title: "浏览其他位置…", target: self, action: #selector(browseFiles))
        browseButton.bezelStyle = .rounded
        browseButton.toolTip = "从任意目录选择 .app 应用（按住 ⌘ 或 ⇧ 可多选）"

        countLabel.font = .systemFont(ofSize: 12)
        countLabel.textColor = .secondaryLabelColor
        countLabel.setContentHuggingPriority(.defaultHigh, for: .horizontal)

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let cancelButton = NSButton(title: "取消", target: self, action: #selector(cancel))
        cancelButton.bezelStyle = .rounded
        cancelButton.keyEquivalent = "\u{1b}"

        let bottomBar = NSStackView(views: [browseButton, spacer, countLabel, cancelButton, addButton])
        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        bottomBar.orientation = .horizontal
        bottomBar.alignment = .centerY
        bottomBar.spacing = 8

        content.addSubview(titleLabel)
        content.addSubview(searchField)
        content.addSubview(scrollView)
        content.addSubview(bottomBar)

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            titleLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 18),
            titleLabel.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -18),

            searchField.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 10),
            searchField.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 18),
            searchField.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -18),

            scrollView.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 10),
            scrollView.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 18),
            scrollView.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -18),
            scrollView.bottomAnchor.constraint(equalTo: bottomBar.topAnchor, constant: -14),

            bottomBar.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 18),
            bottomBar.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -18),
            bottomBar.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
        ])
    }

    func controlTextDidChange(_ obj: Notification) {
        let query = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty {
            filteredApps = allApps
        } else {
            filteredApps = allApps.filter {
                $0.appName.localizedCaseInsensitiveContains(query)
                    || ($0.bundleIdentifier?.localizedCaseInsensitiveContains(query) ?? false)
            }
        }
        tableView.reloadData()
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        filteredApps.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard filteredApps.indices.contains(row) else { return nil }
        let app = filteredApps[row]

        let cell = NSView()

        let checkbox = NSButton(checkboxWithTitle: "", target: self, action: #selector(toggleCheckbox(_:)))
        checkbox.translatesAutoresizingMaskIntoConstraints = false
        checkbox.tag = row
        if app.isAlreadyAdded {
            checkbox.state = .on
            checkbox.isEnabled = false
        } else {
            checkbox.state = selectedPaths.contains(app.appPath) ? .on : .off
            checkbox.isEnabled = true
        }

        let icon: NSImage
        if let cached = iconCache[app.appPath] {
            icon = cached
        } else {
            let loaded = NSWorkspace.shared.icon(forFile: app.appPath)
            loaded.size = NSSize(width: 20, height: 20)
            iconCache[app.appPath] = loaded
            icon = loaded
        }
        let iconView = NSImageView(image: icon)
        iconView.translatesAutoresizingMaskIntoConstraints = false

        let nameLabel = NSTextField(labelWithString: app.appName)
        nameLabel.font = .systemFont(ofSize: 13)
        nameLabel.textColor = app.isAlreadyAdded ? .secondaryLabelColor : .labelColor
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.translatesAutoresizingMaskIntoConstraints = false

        cell.addSubview(checkbox)
        cell.addSubview(iconView)
        cell.addSubview(nameLabel)

        var constraints: [NSLayoutConstraint] = [
            checkbox.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 8),
            checkbox.centerYAnchor.constraint(equalTo: cell.centerYAnchor),

            iconView.leadingAnchor.constraint(equalTo: checkbox.trailingAnchor, constant: 4),
            iconView.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 20),
            iconView.heightAnchor.constraint(equalToConstant: 20),

            nameLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
            nameLabel.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ]

        if app.isAlreadyAdded {
            let badge = NSTextField(labelWithString: "已添加")
            badge.font = .systemFont(ofSize: 11)
            badge.textColor = .tertiaryLabelColor
            badge.translatesAutoresizingMaskIntoConstraints = false
            badge.setContentHuggingPriority(.required, for: .horizontal)
            cell.addSubview(badge)
            constraints.append(contentsOf: [
                badge.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -10),
                badge.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: badge.leadingAnchor, constant: -8),
            ])
        } else {
            constraints.append(nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -10))
        }

        NSLayoutConstraint.activate(constraints)
        return cell
    }

    @objc private func toggleCheckbox(_ sender: NSButton) {
        toggleApp(at: sender.tag)
    }

    @objc private func tableRowClicked() {
        let row = tableView.clickedRow
        guard row >= 0 else { return }
        toggleApp(at: row)
    }

    private func toggleApp(at row: Int) {
        guard filteredApps.indices.contains(row) else { return }
        let app = filteredApps[row]
        guard !app.isAlreadyAdded else { return }
        if selectedPaths.contains(app.appPath) {
            selectedPaths.remove(app.appPath)
        } else {
            selectedPaths.insert(app.appPath)
        }
        tableView.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: 0))
        updateCountLabel()
    }

    private func updateCountLabel() {
        let count = selectedPaths.count
        countLabel.stringValue = count > 0 ? "已选 \(count) 个" : ""
        addButton.isEnabled = count > 0
    }

    @objc private func confirmSelection() {
        let chosen = allApps.filter { selectedPaths.contains($0.appPath) }
        dismissSheet()
        onConfirm(chosen)
    }

    @objc private func browseFiles() {
        dismissSheet()
        onBrowseFiles()
    }

    @objc private func cancel() {
        dismissSheet()
    }

    private func dismissSheet() {
        if let parent = parentWindow {
            parent.endSheet(sheetWindow)
        } else {
            sheetWindow.orderOut(nil)
        }
    }

    private static func discoverInstalledApps(existingPaths: Set<String>) -> [DiscoveredApp] {
        let fm = FileManager.default
        let searchRoots = [
            "/Applications",
            "/System/Applications",
            (NSHomeDirectory() as NSString).appendingPathComponent("Applications"),
        ]

        var seenPaths: Set<String> = []
        var result: [DiscoveredApp] = []

        func collectApp(at url: URL) {
            let path = url.standardizedFileURL.path
            guard !seenPaths.contains(path), fm.fileExists(atPath: path) else { return }
            seenPaths.insert(path)
            let name = fm.displayName(atPath: path)
            let bundleID = Bundle(url: url)?.bundleIdentifier
            result.append(DiscoveredApp(
                appName: name,
                appPath: path,
                bundleIdentifier: bundleID,
                isAlreadyAdded: existingPaths.contains(path)
            ))
        }

        func scanDirectory(_ dirPath: String, depth: Int) {
            guard depth >= 0 else { return }
            let dirURL = URL(fileURLWithPath: dirPath)
            guard let entries = try? fm.contentsOfDirectory(
                at: dirURL,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else { return }
            for entry in entries {
                if entry.pathExtension.lowercased() == "app" {
                    collectApp(at: entry)
                } else if depth > 0,
                          (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                    scanDirectory(entry.path, depth: depth - 1)
                }
            }
        }

        for root in searchRoots {
            scanDirectory(root, depth: 1)
        }
        collectApp(at: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"))

        result.sort { $0.appName.localizedStandardCompare($1.appName) == .orderedAscending }
        return result
    }
}
