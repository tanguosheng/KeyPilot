import AppKit

/// Small centered overlay that confirms a hot key fired. It never receives
/// mouse events and hides itself after the configured hold and fade times.
final class ToastController {
    static let shared = ToastController()

    private let panel: NSPanel
    private let content: ToastContentView
    private var hideWorkItem: DispatchWorkItem?
    private var fadeGeneration = 0

    private init() {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 156, height: 120),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.ignoresMouseEvents = true
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        self.panel = panel

        let content = ToastContentView()
        content.autoresizingMask = [.width, .height]
        panel.contentView = content
        self.content = content
    }

    func show(_ id: HotKeyID) {
        show(keyCode: HotKeySettings.keyCode(id), modifiers: HotKeySettings.modifiers(id))
    }

    func show(keyCode: UInt32, modifiers: UInt32) {
        content.update(
            keyCode: keyCode,
            modifiers: modifiers,
            background: AppSettings.toastBackgroundColor,
            text: AppSettings.toastTextColor
        )
        let size = content.preferredSize
        panel.setContentSize(size)

        if let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame {
            panel.setFrameOrigin(
                NSPoint(
                    x: (visible.midX - size.width / 2).rounded(),
                    y: (visible.midY - size.height / 2).rounded()
                )
            )
        }

        fadeGeneration += 1
        let generation = fadeGeneration
        hideWorkItem?.cancel()
        panel.contentView?.layer?.removeAllAnimations()
        panel.alphaValue = 1
        panel.orderFrontRegardless()

        let hold = AppSettings.toastHoldMilliseconds
        let fade = AppSettings.toastFadeMilliseconds
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            guard fade > 0 else {
                self.panel.orderOut(nil)
                return
            }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = Double(fade) / 1000
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                self.panel.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                guard let self, self.fadeGeneration == generation else { return }
                self.panel.orderOut(nil)
                self.panel.alphaValue = 1
            })
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(hold) / 1000, execute: work)
    }

    /// Applies newly chosen colors to a hint that is currently on screen.
    func refreshAppearance() {
        guard panel.isVisible else { return }
        content.applyColors(
            background: AppSettings.toastBackgroundColor,
            text: AppSettings.toastTextColor
        )
    }
}
