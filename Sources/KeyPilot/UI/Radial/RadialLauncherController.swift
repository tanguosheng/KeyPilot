import AppKit
import Carbon

final class RadialLauncherController {
    static let shared = RadialLauncherController()

    private let panel: RadialPalettePanel
    private let containerView: NSView
    private let effectView: NSVisualEffectView
    private let overlayView: RadialOverlayView

    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var globalKeyMonitor: Any?
    private var localKeyMonitor: Any?
    private var holdPollTimer: Timer?
    private var isHoldSession = false
    private var holdKeyCode: UInt32 = 0
    private var holdModifiers: UInt32 = 0
    private var animationGeneration = 0

    private static let shadowPadding: CGFloat = 16

    private init() {
        let initialDiameter: CGFloat = 320
        let panelSize = initialDiameter + Self.shadowPadding * 2
        let panel = RadialPalettePanel(
            contentRect: NSRect(x: 0, y: 0, width: panelSize, height: panelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.ignoresMouseEvents = false
        panel.acceptsMouseMovedEvents = true
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        self.panel = panel

        let container = NSView(frame: NSRect(x: 0, y: 0, width: panelSize, height: panelSize))
        container.wantsLayer = true
        container.layer?.masksToBounds = false
        self.containerView = container

        let circleRect = NSRect(
            x: Self.shadowPadding,
            y: Self.shadowPadding,
            width: initialDiameter,
            height: initialDiameter
        )

        let effectView = NSVisualEffectView(frame: circleRect)
        effectView.material = .fullScreenUI
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.alphaValue = 0.72
        effectView.wantsLayer = true
        self.effectView = effectView
        container.addSubview(effectView)

        let overlayView = RadialOverlayView(frame: circleRect)
        self.overlayView = overlayView
        container.addSubview(overlayView)

        panel.contentView = container

        overlayView.onSelectApp = { [weak self] item in
            self?.dismiss(animated: false)
            AppLauncher.openRadialApp(item)
        }
        overlayView.onDismiss = { [weak self] in
            self?.dismiss(animated: true)
        }
    }

    var isVisible: Bool {
        panel.isVisible
    }

    func toggleAtMouseLocation() {
        if panel.isVisible {
            dismiss(animated: true)
        } else {
            showAtMouseLocation(holdMode: false, keyCode: 0, modifiers: 0)
        }
    }

    private func makeRingMaskImage(diameter: CGFloat, innerRadius: CGFloat) -> NSImage {
        let size = NSSize(width: diameter, height: diameter)
        return NSImage(size: size, flipped: false) { rect in
            NSGraphicsContext.current?.shouldAntialias = true
            let path = NSBezierPath(ovalIn: rect)
            let holeDiameter = innerRadius * 2
            let holeRect = NSRect(
                x: (diameter - holeDiameter) / 2,
                y: (diameter - holeDiameter) / 2,
                width: holeDiameter,
                height: holeDiameter
            )
            path.appendOval(in: holeRect)
            path.windingRule = .evenOdd
            NSColor.black.setFill()
            path.fill()
            return true
        }
    }

    func showAtMouseLocation(holdMode: Bool, keyCode: UInt32, modifiers: UInt32) {
        if holdMode && isHoldSession && panel.isVisible {
            return
        }
        let items = RadialAppStore.load()
        let mouse = NSEvent.mouseLocation
        let targetScreen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let maxOuterRadius: CGFloat
        if let visible = targetScreen?.visibleFrame {
            maxOuterRadius = floor(min(visible.width, visible.height) * 0.47)
        } else {
            maxOuterRadius = 400
        }
        let layout = RadialLayout.compute(count: items.count, maxOuterRadius: maxOuterRadius)
        let outerRadius = layout.outerRadius
        let innerRadius = layout.innerRadius
        let diameter = outerRadius * 2
        let panelSize = diameter + Self.shadowPadding * 2

        overlayView.outerRadius = outerRadius
        overlayView.innerRadius = innerRadius
        overlayView.baseIconSize = layout.iconSize
        overlayView.items = items

        panel.setContentSize(NSSize(width: panelSize, height: panelSize))
        containerView.frame = NSRect(x: 0, y: 0, width: panelSize, height: panelSize)
        let circleRect = NSRect(
            x: Self.shadowPadding,
            y: Self.shadowPadding,
            width: diameter,
            height: diameter
        )
        effectView.frame = circleRect
        effectView.maskImage = makeRingMaskImage(diameter: diameter, innerRadius: innerRadius)
        overlayView.frame = circleRect

        var origin: NSPoint
        if AppSettings.radialPositionMode == .screenCenter, let visible = targetScreen?.visibleFrame {
            origin = NSPoint(x: visible.midX - panelSize / 2, y: visible.midY - panelSize / 2)
        } else {
            origin = NSPoint(x: mouse.x - panelSize / 2, y: mouse.y - panelSize / 2)
            if let visible = targetScreen?.visibleFrame {
                let minX = visible.minX - Self.shadowPadding + 8
                let maxX = visible.maxX - panelSize + Self.shadowPadding - 8
                let minY = visible.minY - Self.shadowPadding + 8
                let maxY = visible.maxY - panelSize + Self.shadowPadding - 8
                origin.x = min(max(origin.x, minX), maxX)
                origin.y = min(max(origin.y, minY), maxY)
            }
        }
        panel.setFrameOrigin(NSPoint(x: origin.x.rounded(), y: origin.y.rounded()))
        let windowPoint = panel.convertPoint(fromScreen: mouse)
        overlayView.updateHover(forWindowPoint: windowPoint)

        isHoldSession = holdMode
        holdKeyCode = keyCode
        holdModifiers = modifiers
        stopHoldPoll()
        if holdMode {
            startHoldPoll()
        }

        installEventMonitors()

        animationGeneration += 1
        panel.alphaValue = 0
        panel.orderFrontRegardless()

        if let layer = containerView.layer {
            layer.removeAllAnimations()
            let scale = CABasicAnimation(keyPath: "transform")
            let fromTransform = centeredScaleTransform(0.86, size: containerView.bounds.size)
            scale.fromValue = NSValue(caTransform3D: fromTransform)
            scale.toValue = NSValue(caTransform3D: CATransform3DIdentity)
            scale.duration = 0.14
            scale.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(scale, forKey: "radialAppearScale")
        }

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.14
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            self.panel.animator().alphaValue = 1
        }
    }

    func handleHotKeyReleased() {
        guard isHoldSession, panel.isVisible else { return }
        if AppSettings.radialLaunchOnRelease, let item = overlayView.hoveredItemAtCurrentMouseLocation() {
            dismiss(animated: false)
            AppLauncher.openRadialApp(item)
        } else {
            dismiss(animated: true)
        }
    }

    func dismiss(animated: Bool) {
        stopHoldPoll()
        isHoldSession = false
        removeEventMonitors()
        NSCursor.arrow.set()

        guard panel.isVisible else { return }
        animationGeneration += 1
        let generation = animationGeneration

        guard animated else {
            panel.orderOut(nil)
            panel.alphaValue = 1
            return
        }

        if let layer = containerView.layer {
            layer.removeAllAnimations()
            let scale = CABasicAnimation(keyPath: "transform")
            let toTransform = centeredScaleTransform(0.90, size: containerView.bounds.size)
            scale.fromValue = NSValue(caTransform3D: CATransform3DIdentity)
            scale.toValue = NSValue(caTransform3D: toTransform)
            scale.duration = 0.10
            scale.timingFunction = CAMediaTimingFunction(name: .easeIn)
            layer.add(scale, forKey: "radialDismissScale")
        }

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.10
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            self.panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self, self.animationGeneration == generation else { return }
            self.panel.orderOut(nil)
            self.panel.alphaValue = 1
        })
    }

    private func centeredScaleTransform(_ scale: CGFloat, size: CGSize) -> CATransform3D {
        let cx = size.width / 2
        let cy = size.height / 2
        var t = CATransform3DIdentity
        t = CATransform3DTranslate(t, cx, cy, 0)
        t = CATransform3DScale(t, scale, scale, 1)
        t = CATransform3DTranslate(t, -cx, -cy, 0)
        return t
    }

    private func startHoldPoll() {
        guard holdModifiers != 0 else { return }
        holdPollTimer = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { [weak self] _ in
            guard let self, self.isHoldSession, self.panel.isVisible else { return }
            if !self.requiredModifiersHeld(NSEvent.modifierFlags) {
                self.handleHotKeyReleased()
            }
        }
    }

    private func stopHoldPoll() {
        holdPollTimer?.invalidate()
        holdPollTimer = nil
    }

    private func requiredModifiersHeld(_ flags: NSEvent.ModifierFlags) -> Bool {
        if holdModifiers & UInt32(cmdKey) != 0 && !flags.contains(.command) { return false }
        if holdModifiers & UInt32(optionKey) != 0 && !flags.contains(.option) { return false }
        if holdModifiers & UInt32(controlKey) != 0 && !flags.contains(.control) { return false }
        if holdModifiers & UInt32(shiftKey) != 0 && !flags.contains(.shift) { return false }
        return true
    }

    private func installEventMonitors() {
        removeEventMonitors()
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            DispatchQueue.main.async {
                self?.dismiss(animated: true)
            }
        }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            guard let self, self.panel.isVisible else { return event }
            if event.window !== self.panel {
                self.dismiss(animated: true)
            } else {
                let pt = event.locationInWindow
                if !self.effectView.frame.contains(pt) {
                    self.dismiss(animated: true)
                    return nil
                }
            }
            return event
        }
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if event.keyCode == UInt16(kVK_Escape) {
                DispatchQueue.main.async {
                    self?.dismiss(animated: true)
                }
            }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self, self.panel.isVisible else { return event }
            if event.keyCode == UInt16(kVK_Escape) {
                self.dismiss(animated: true)
                return nil
            }
            return event
        }
    }

    private func removeEventMonitors() {
        if let monitor = globalMouseMonitor {
            NSEvent.removeMonitor(monitor)
            globalMouseMonitor = nil
        }
        if let monitor = localMouseMonitor {
            NSEvent.removeMonitor(monitor)
            localMouseMonitor = nil
        }
        if let monitor = globalKeyMonitor {
            NSEvent.removeMonitor(monitor)
            globalKeyMonitor = nil
        }
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
    }
}
