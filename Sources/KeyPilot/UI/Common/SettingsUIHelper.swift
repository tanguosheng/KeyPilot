import AppKit

/// Shared factory helpers for building consistent Settings UI rows and controls.
enum SettingsUI {
    static func makeSection(_ title: String, rows: [NSView]) -> NSStackView {
        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        titleLabel.textColor = .secondaryLabelColor

        let body = NSStackView()
        body.orientation = .vertical
        body.alignment = .leading
        body.spacing = 10
        for row in rows {
            body.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true
        }

        let section = NSStackView(views: [titleLabel, body])
        section.orientation = .vertical
        section.alignment = .leading
        section.spacing = 7
        body.widthAnchor.constraint(equalTo: section.widthAnchor).isActive = true
        return section
    }

    static func makeTabContainer(sections: [NSView], width: CGFloat, fillHeight: Bool = false) -> NSView {
        let container = NSView()
        let stack = NSStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16

        for section in sections {
            stack.addArrangedSubview(section)
            section.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }

        container.addSubview(stack)
        var constraints = [
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            stack.widthAnchor.constraint(equalToConstant: width),
        ]
        if fillHeight {
            constraints.append(stack.bottomAnchor.constraint(equalTo: container.bottomAnchor))
        } else {
            constraints.append(stack.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor))
        }
        NSLayoutConstraint.activate(constraints)
        return container
    }

    static func makeHeaderRow() -> NSStackView {
        let feature = headerLabel("功能")
        feature.widthAnchor.constraint(equalToConstant: 170).isActive = true
        let shortcut = headerLabel("快捷键")
        shortcut.widthAnchor.constraint(equalToConstant: 170).isActive = true
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let enabled = headerLabel("启用")
        enabled.alignment = .center
        enabled.widthAnchor.constraint(equalToConstant: 36).isActive = true

        let row = NSStackView(views: [feature, shortcut, spacer, enabled])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 12
        return row
    }

    static func headerLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 11, weight: .semibold)
        label.textColor = .secondaryLabelColor
        return label
    }

    static func makeIndentedHint(_ text: String, maxWidth: CGFloat) -> NSStackView {
        let hint = NSTextField(wrappingLabelWithString: text)
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        hint.preferredMaxLayoutWidth = maxWidth
        let row = NSStackView(views: [indentSpacer(), hint])
        row.orientation = .horizontal
        row.alignment = .top
        row.spacing = 6
        return row
    }

    static func unitLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 12)
        label.textColor = .secondaryLabelColor
        return label
    }

    static func settingLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 12)
        return label
    }

    static func indentSpacer() -> NSView {
        let view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.widthAnchor.constraint(equalToConstant: 19).isActive = true
        view.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return view
    }

    static func columnGap() -> NSView {
        let view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.widthAnchor.constraint(equalToConstant: 8).isActive = true
        view.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return view
    }

    static func colorColumnGap() -> NSView {
        let view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.widthAnchor.constraint(equalToConstant: 10).isActive = true
        view.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return view
    }

    static func trailingSpacer() -> NSView {
        let view = NSView()
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return view
    }

    static func makeColorWell(color: NSColor, target: AnyObject, action: Selector, toolTip: String) -> NSColorWell {
        NSColorPanel.shared.showsAlpha = true
        let well = NSColorWell()
        well.color = color
        well.target = target
        well.action = action
        well.toolTip = toolTip
        well.translatesAutoresizingMaskIntoConstraints = false
        well.widthAnchor.constraint(equalToConstant: 40).isActive = true
        well.heightAnchor.constraint(equalToConstant: 24).isActive = true
        return well
    }

    static func makeMillisecondsField(value: Int, maxValue: Int, delegate: NSTextFieldDelegate) -> NSTextField {
        let field = NSTextField()
        field.translatesAutoresizingMaskIntoConstraints = false
        field.alignment = .right
        field.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        let formatter = NumberFormatter()
        formatter.numberStyle = .none
        formatter.minimum = 0
        formatter.maximum = NSNumber(value: maxValue)
        formatter.allowsFloats = false
        field.formatter = formatter
        field.integerValue = value
        field.delegate = delegate
        field.widthAnchor.constraint(equalToConstant: 56).isActive = true
        return field
    }

    static func parseMilliseconds(from field: NSTextField?, stored: Int, maxValue: Int) -> Int {
        guard let field else { return stored }
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsed = Int(text) else {
            field.integerValue = stored
            return stored
        }
        let clamped = min(maxValue, max(0, parsed))
        field.integerValue = clamped
        return clamped
    }

    static func makeIconButton(symbolName: String,
                               toolTip: String,
                               target: AnyObject,
                               action: Selector,
                               tag: Int) -> NSButton {
        let button = NSButton()
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.isBordered = false
        button.target = target
        button.action = action
        button.tag = tag
        button.toolTip = toolTip
        button.setAccessibilityLabel(toolTip)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(equalToConstant: 22).isActive = true
        button.heightAnchor.constraint(equalToConstant: 22).isActive = true
        if let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: toolTip)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .medium)) {
            button.image = img
        }
        return button
    }
}
