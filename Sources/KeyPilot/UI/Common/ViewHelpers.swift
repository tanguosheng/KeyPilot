import AppKit

@inline(never)
func nonNilFont(_ font: NSFont) -> NSFont? {
    unsafeBitCast(font, to: Int.self) == 0 ? nil : font
}

@inline(never)
func nonNilColor(_ color: NSColor) -> NSColor? {
    unsafeBitCast(color, to: Int.self) == 0 ? nil : color
}

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class SaveNoticeView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.backgroundColor = NSColor(srgbRed: 0.16, green: 0.16, blue: 0.16, alpha: 0.90).cgColor
        layer?.cornerRadius = 10
        layer?.masksToBounds = true
        isHidden = true
        alphaValue = 0

        let stack = NSStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 8

        if let symbol = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 16, weight: .medium)) {
            let iconView = NSImageView(image: symbol)
            iconView.contentTintColor = .systemGreen
            stack.addArrangedSubview(iconView)
        }

        let label = NSTextField(labelWithString: "保存成功")
        label.font = .systemFont(ofSize: 14, weight: .medium)
        label.textColor = .white
        stack.addArrangedSubview(label)

        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -20),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}
