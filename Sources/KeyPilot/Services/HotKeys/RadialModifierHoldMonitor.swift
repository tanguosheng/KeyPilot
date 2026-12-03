import AppKit
import Carbon

/// Detects holding a single modifier key (such as Option) alone for a brief
/// threshold to open the radial palette, and dismisses (or launches) on release.
/// Any other key press, extra modifier, or mouse click before the threshold
/// cancels the pending hold so normal shortcuts like ⌘C / ⌘Tab / ⌘Click stay unaffected.
final class RadialModifierHoldMonitor {
    static let shared = RadialModifierHoldMonitor()

    private static let modifierKeyCodes: Set<CGKeyCode> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]

    private var targetModifier: UInt32 = 0
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var pendingShowWork: DispatchWorkItem?
    private var isHolding = false
    private var triggeredForCurrentHold = false
    private var cancelledForCurrentHold = false
    private var keyPollTimer: Timer?

    private init() {}

    func configure(enabled: Bool, modifier: UInt32) {
        stop()
        guard enabled, modifier != 0 else { return }
        targetModifier = modifier
        let mask: NSEvent.EventTypeMask = [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            DispatchQueue.main.async {
                self?.handle(event)
            }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            self?.handle(event)
            return event
        }
    }

    func stop() {
        stopKeyPoll()
        pendingShowWork?.cancel()
        pendingShowWork = nil
        isHolding = false
        triggeredForCurrentHold = false
        cancelledForCurrentHold = false
        targetModifier = 0
        if let monitor = globalMonitor {
            NSEvent.removeMonitor(monitor)
            globalMonitor = nil
        }
        if let monitor = localMonitor {
            NSEvent.removeMonitor(monitor)
            localMonitor = nil
        }
    }

    /// Another app's global hot key (e.g. ⌥Space) swallows the key press before
    /// NSEvent monitors see it, so poll the hardware key state while holding.
    private func startKeyPoll() {
        keyPollTimer?.invalidate()
        keyPollTimer = Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { [weak self] _ in
            guard let self, self.isHolding || self.triggeredForCurrentHold else { return }
            for code in 0..<128 {
                let keyCode = CGKeyCode(code)
                guard !Self.modifierKeyCodes.contains(keyCode) else { continue }
                if CGEventSource.keyState(.combinedSessionState, key: keyCode) {
                    self.handleOtherKeyPressed()
                    return
                }
            }
        }
    }

    private func stopKeyPoll() {
        keyPollTimer?.invalidate()
        keyPollTimer = nil
    }

    private func handleOtherKeyPressed() {
        if triggeredForCurrentHold {
            triggeredForCurrentHold = false
            cancelPendingHold()
            RadialLauncherController.shared.dismiss(animated: true)
        } else if isHolding {
            cancelPendingHold()
        }
    }

    private func targetFlag() -> NSEvent.ModifierFlags {
        if targetModifier & UInt32(cmdKey) != 0 { return .command }
        if targetModifier & UInt32(optionKey) != 0 { return .option }
        if targetModifier & UInt32(controlKey) != 0 { return .control }
        if targetModifier & UInt32(shiftKey) != 0 { return .shift }
        return []
    }

    private func handle(_ event: NSEvent) {
        let target = targetFlag()
        guard !target.isEmpty else { return }

        if event.type != .flagsChanged {
            if event.type == .keyDown {
                handleOtherKeyPressed()
            } else if isHolding && !triggeredForCurrentHold {
                // Mouse click before the palette opened cancels the pending hold.
                cancelPendingHold()
            }
            return
        }

        let active = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let targetDown = active.contains(target)
        let onlyTargetDown = (active == target)

        if onlyTargetDown {
            guard !isHolding, !cancelledForCurrentHold else { return }
            isHolding = true
            triggeredForCurrentHold = false
            startKeyPoll()
            pendingShowWork?.cancel()
            if AppSettings.radialTriggerMode == .hold {
                let modifier = targetModifier
                let work = DispatchWorkItem { [weak self] in
                    guard let self, self.isHolding, !self.cancelledForCurrentHold else { return }
                    let liveActive = NSEvent.modifierFlags.intersection([.command, .option, .control, .shift])
                    guard liveActive == target else {
                        self.cancelPendingHold()
                        return
                    }
                    self.triggeredForCurrentHold = true
                    RadialLauncherController.shared.showAtMouseLocation(
                        holdMode: true,
                        keyCode: HotKeyConstants.modifierOnlyKeyCode,
                        modifiers: modifier
                    )
                }
                pendingShowWork = work
                let delay = Double(AppSettings.radialHoldDelayMilliseconds) / 1000.0
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
            }
        } else if !targetDown {
            // Target modifier was released.
            stopKeyPoll()
            let wasHolding = isHolding
            let wasTriggered = triggeredForCurrentHold
            let wasCancelled = cancelledForCurrentHold
            pendingShowWork?.cancel()
            pendingShowWork = nil
            isHolding = false
            triggeredForCurrentHold = false
            cancelledForCurrentHold = false
            if AppSettings.radialTriggerMode == .hold {
                if wasTriggered {
                    RadialLauncherController.shared.handleHotKeyReleased()
                }
            } else if wasHolding && !wasCancelled {
                RadialLauncherController.shared.toggleAtMouseLocation()
            }
        } else {
            // Another modifier was added while holding target (e.g. ⌘⇧).
            handleOtherKeyPressed()
        }
    }

    private func cancelPendingHold() {
        pendingShowWork?.cancel()
        pendingShowWork = nil
        isHolding = false
        cancelledForCurrentHold = true
    }
}
