import AppKit
import Carbon

final class ShortcutRecorderView: NSView {
    private static var cachedMonospacedFont: NSFont?

    private static func resolveFont() -> NSFont? {
        if let cached = cachedMonospacedFont {
            return cached
        }
        if let mono = nonNilFont(NSFont.monospacedSystemFont(ofSize: 12, weight: .medium)) {
            cachedMonospacedFont = mono
            return mono
        }
        return NSFont.userFixedPitchFont(ofSize: 12)
            ?? nonNilFont(NSFont.systemFont(ofSize: 12, weight: .medium))
            ?? nonNilFont(NSFont.labelFont(ofSize: 12))
    }
    var keyCode: UInt32 {
        didSet { needsDisplay = true }
    }
    var modifiers: UInt32 {
        didSet { needsDisplay = true }
    }
    var isFunctionEnabled = true {
        didSet { needsDisplay = true }
    }
    var hasShortcut = true {
        didSet { needsDisplay = true }
    }
    var allowsModifierOnly = false
    var onBeginRecording: (() -> Void)?
    var onCommit: ((UInt32, UInt32) -> Bool)?
    var onCancel: (() -> Void)?

    private(set) var isRecording = false
    private var keyMonitor: Any?
    private var pendingSoloModifier: UInt32?

    init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.defaultHigh, for: .horizontal)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        removeKeyMonitor()
    }

    override var acceptsFirstResponder: Bool { isFunctionEnabled }
    override var canBecomeKeyView: Bool { isFunctionEnabled }

    override func resetCursorRects() {
        if isFunctionEnabled {
            addCursorRect(bounds, cursor: .pointingHand)
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard isFunctionEnabled else { return }
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(self)
        beginRecording()
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else {
            super.keyDown(with: event)
            return
        }
        // Normally the local monitor consumes keys first; this is a fallback.
        _ = record(event)
    }

    /// Starts capturing keys. A local monitor is used because AppKit turns some
    /// combinations such as ⌘esc and ⌃esc into `cancelOperation:` instead of
    /// delivering them to `keyDown`, which made them impossible to record.
    private func beginRecording() {
        guard !isRecording else { return }
        isRecording = true
        pendingSoloModifier = nil
        needsDisplay = true
        installKeyMonitor()
        onBeginRecording?()
    }

    /// Stops recording without committing and without reporting a cancel.
    func endRecording() {
        guard isRecording else { return }
        stopRecording()
        if window?.firstResponder === self {
            window?.makeFirstResponder(nil)
        }
    }

    private func stopRecording() {
        removeKeyMonitor()
        isRecording = false
        pendingSoloModifier = nil
        needsDisplay = true
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        let mask: NSEvent.EventTypeMask = allowsModifierOnly ? [.keyDown, .flagsChanged] : [.keyDown]
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            guard let self = self, self.isRecording else { return event }
            // Ignore keys aimed at another window (for example an alert sheet).
            if let eventWindow = event.window, eventWindow !== self.window {
                return event
            }
            if event.type == .flagsChanged {
                return self.recordFlagsChanged(event) ? nil : event
            }
            self.pendingSoloModifier = nil
            return self.record(event) ? nil : event
        }
    }

    private func recordFlagsChanged(_ event: NSEvent) -> Bool {
        guard isRecording, allowsModifierOnly else { return false }
        let active = event.modifierFlags
            .intersection(.deviceIndependentFlagsMask)
            .intersection([.command, .option, .control, .shift])

        if active.isEmpty {
            if let solo = pendingSoloModifier {
                pendingSoloModifier = nil
                guard onCommit?(HotKeyConstants.modifierOnlyKeyCode, solo) ?? false else { return true }
                self.keyCode = HotKeyConstants.modifierOnlyKeyCode
                self.modifiers = solo
                self.hasShortcut = true
                finish(commit: true)
                return true
            }
            return false
        }

        // Track a single modifier key held cleanly by itself.
        if active == .command {
            pendingSoloModifier = UInt32(cmdKey)
        } else if active == .option {
            pendingSoloModifier = UInt32(optionKey)
        } else if active == .control {
            pendingSoloModifier = UInt32(controlKey)
        } else if active == .shift {
            pendingSoloModifier = UInt32(shiftKey)
        } else {
            // Multiple modifiers pressed together -> user is typing a combo.
            pendingSoloModifier = nil
        }
        return false
    }

    private func removeKeyMonitor() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }

    /// Handles one key press. Returns true when the event was consumed.
    private func record(_ event: NSEvent) -> Bool {
        guard isRecording else { return false }
        if event.isARepeat { return true }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let active = flags.intersection([.command, .option, .control, .shift])
        let pressedKeyCode = UInt32(event.keyCode)

        // Escape on its own cancels recording.
        if pressedKeyCode == UInt32(kVK_Escape) && active.isEmpty {
            finish(commit: false)
            return true
        }

        // Function keys work on their own; other keys need ⌘, ⌥ or ⌃.
        let isFunctionKey = ShortcutFormatter.isFunctionKey(pressedKeyCode)
        guard active.contains(.command) || active.contains(.option) || active.contains(.control) || isFunctionKey else {
            NSSound.beep()
            return true
        }

        var carbonModifiers: UInt32 = 0
        if active.contains(.control) { carbonModifiers |= UInt32(controlKey) }
        if active.contains(.option) { carbonModifiers |= UInt32(optionKey) }
        if active.contains(.shift) { carbonModifiers |= UInt32(shiftKey) }
        if active.contains(.command) { carbonModifiers |= UInt32(cmdKey) }

        guard onCommit?(pressedKeyCode, carbonModifiers) ?? false else { return true }
        self.keyCode = pressedKeyCode
        self.modifiers = carbonModifiers
        self.hasShortcut = true
        finish(commit: true)
        return true
    }

    override func resignFirstResponder() -> Bool {
        if isRecording {
            stopRecording()
            onCancel?()
        }
        return true
    }

    private func finish(commit: Bool) {
        endRecording()
        if !commit {
            onCancel?()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.75, dy: 0.75)
        let path = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)

        let fillColor: NSColor
        let strokeColor: NSColor
        if isRecording {
            fillColor = NSColor.controlAccentColor.withAlphaComponent(0.16)
            strokeColor = NSColor.controlAccentColor
        } else if isFunctionEnabled {
            fillColor = NSColor.textBackgroundColor
            strokeColor = NSColor.separatorColor
        } else {
            fillColor = NSColor.controlBackgroundColor.withAlphaComponent(0.6)
            strokeColor = NSColor.separatorColor.withAlphaComponent(0.5)
        }
        fillColor.setFill()
        path.fill()
        strokeColor.setStroke()
        path.lineWidth = isRecording ? 1.5 : 1
        path.stroke()

        let text: String
        let color: NSColor
        if !isFunctionEnabled {
            text = "未启用"
            color = NSColor.tertiaryLabelColor
        } else if isRecording {
            text = "按下快捷键…"
            color = NSColor.controlAccentColor
        } else if !hasShortcut {
            text = "点击设置快捷键"
            color = NSColor.secondaryLabelColor
        } else {
            text = ShortcutFormatter.description(keyCode: keyCode, modifiers: modifiers)
            color = NSColor.labelColor
        }
        var attributes: [NSAttributedString.Key: Any] = [:]
        if let font = Self.resolveFont() {
            attributes[.font] = font
        }
        if let foreground = nonNilColor(color) {
            attributes[.foregroundColor] = foreground
        }
        let size = (text as NSString).size(withAttributes: attributes)
        let point = NSPoint(x: (bounds.width - size.width) / 2,
                            y: (bounds.height - size.height) / 2)
        (text as NSString).draw(at: point, withAttributes: attributes)
    }
}
