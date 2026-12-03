import AppKit
import Carbon

final class ToastContentView: NSView {
    private static let shortcutFont = NSFont.systemFont(ofSize: 32, weight: .medium)
    private static let cornerRadius: CGFloat = 10
    private static let minimumWidth: CGFloat = 132
    private static let height: CGFloat = 120
    private static let horizontalPadding: CGFloat = 28

    private let shortcutLabel = NSTextField(labelWithString: "")
    private var shortcut = ""

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = Self.cornerRadius
        layer?.masksToBounds = true

        shortcutLabel.translatesAutoresizingMaskIntoConstraints = false
        shortcutLabel.alignment = .center
        shortcutLabel.maximumNumberOfLines = 1
        addSubview(shortcutLabel)

        NSLayoutConstraint.activate([
            shortcutLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            shortcutLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            shortcutLabel.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor,
                                                   constant: Self.horizontalPadding),
            shortcutLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor,
                                                    constant: -Self.horizontalPadding),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(keyCode: UInt32,
                modifiers: UInt32,
                background: NSColor,
                text: NSColor) {
        shortcut = ShortcutFormatter.hudText(keyCode: keyCode, modifiers: modifiers)
        applyColors(background: background, text: text)
    }

    func applyColors(background: NSColor, text: NSColor) {
        layer?.backgroundColor = background.cgColor
        var attributes: [NSAttributedString.Key: Any] = [:]
        if let font = nonNilFont(Self.shortcutFont) ?? nonNilFont(NSFont.labelFont(ofSize: 32)) {
            attributes[.font] = font
        }
        if let foreground = nonNilColor(text) {
            attributes[.foregroundColor] = foreground
        }
        shortcutLabel.attributedStringValue = NSAttributedString(
            string: shortcut,
            attributes: attributes
        )
    }

    var preferredSize: NSSize {
        let textSize = shortcutLabel.attributedStringValue.size()
        return NSSize(
            width: max(Self.minimumWidth, ceil(textSize.width) + Self.horizontalPadding * 2),
            height: Self.height
        )
    }
}
