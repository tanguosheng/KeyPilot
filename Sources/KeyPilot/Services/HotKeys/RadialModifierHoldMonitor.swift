import AppKit
import Carbon

/// Pure state machine for single-modifier radial launcher detection so every
/// press/release/other-key transition can be reasoned about and unit-tested.
struct RadialModifierHoldState {
    enum Action: Equatable {
        case none
        case startPendingHold
        case cancelHold(dismissVisible: Bool)
        case releaseHold(wasTriggered: Bool, shouldToggle: Bool)
    }

    private(set) var isHolding = false
    private(set) var triggeredForCurrentHold = false
    private(set) var cancelledForCurrentHold = false

    mutating func reset() {
        isHolding = false
        triggeredForCurrentHold = false
        cancelledForCurrentHold = false
    }

    mutating func handleFlagsChanged(
        onlyTargetDown: Bool,
        targetDown: Bool,
        mode: RadialTriggerMode,
        isPanelVisible: Bool
    ) -> Action {
        if onlyTargetDown {
            guard !isHolding, !cancelledForCurrentHold else { return .none }
            isHolding = true
            triggeredForCurrentHold = false
            return .startPendingHold
        } else if !targetDown {
            let wasHolding = isHolding
            let wasTriggered = triggeredForCurrentHold
            let wasCancelled = cancelledForCurrentHold
            reset()
            if mode == .hold {
                return .releaseHold(wasTriggered: wasTriggered, shouldToggle: false)
            } else {
                return .releaseHold(wasTriggered: false, shouldToggle: wasHolding && !wasCancelled)
            }
        } else {
            // Another modifier was added while holding target (e.g. ⌥⌘ or ⌥⇧).
            return handleOtherKeyPressed(isPanelVisible: isPanelVisible)
        }
    }

    mutating func handleOtherKeyPressed(isPanelVisible: Bool) -> Action {
        let shouldDismiss = triggeredForCurrentHold || isPanelVisible
        triggeredForCurrentHold = false
        if isHolding {
            isHolding = false
            cancelledForCurrentHold = true
            return .cancelHold(dismissVisible: shouldDismiss)
        }
        if shouldDismiss {
            return .cancelHold(dismissVisible: true)
        }
        return .none
    }

    mutating func handleMouseDownBeforeShow() -> Action {
        guard isHolding, !triggeredForCurrentHold else { return .none }
        isHolding = false
        cancelledForCurrentHold = true
        return .cancelHold(dismissVisible: false)
    }

    mutating func handleHoldTimerFired(onlyTargetStillDown: Bool, anyOtherKeyDown: Bool) -> Bool {
        guard isHolding, !cancelledForCurrentHold else { return false }
        guard onlyTargetStillDown, !anyOtherKeyDown else {
            isHolding = false
            cancelledForCurrentHold = true
            return false
        }
        triggeredForCurrentHold = true
        return true
    }
}

/// Detects holding a single modifier key (such as Command or Option) alone for a brief
/// threshold to open the radial palette, and dismisses (or launches) on release.
///
/// Uses a single always-on `CGEventTap` for modifier/key/mouse-down events (excluding
/// `mouseMoved` so cursor movement incurs zero wakeups) with fast-path state checks on
/// key and click callbacks, avoiding the race window of dynamically enabling a tap.
final class RadialModifierHoldMonitor {
    static let shared = RadialModifierHoldMonitor()

    private static let modifierKeyCodes: Set<CGKeyCode> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]

    private var targetModifier: UInt32 = 0
    private var eventTap: CFMachPort?
    private var eventTapSource: CFRunLoopSource?
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var pendingShowWork: DispatchWorkItem?
    private var state = RadialModifierHoldState()
    private var keyPollTimer: Timer?

    private init() {}

    func configure(enabled: Bool, modifier: UInt32) {
        stop()
        guard enabled, modifier != 0 else { return }
        targetModifier = modifier
        if !installEventTaps() {
            installNSEventMonitors()
        }
    }

    func stop() {
        stopKeyPoll()
        pendingShowWork?.cancel()
        pendingShowWork = nil
        state.reset()
        targetModifier = 0
        removeEventTaps()
        removeNSEventMonitors()
    }

    static func isAnyNonModifierKeyDown() -> Bool {
        for code in 0..<128 {
            let keyCode = CGKeyCode(code)
            guard !modifierKeyCodes.contains(keyCode) else { continue }
            if CGEventSource.keyState(.combinedSessionState, key: keyCode)
                || CGEventSource.keyState(.hidSystemState, key: keyCode) {
                return true
            }
        }
        return false
    }

    func cancelForExternalHotKey() {
        let cancel = { [weak self] in
            guard let self else { return }
            self.apply(self.state.handleOtherKeyPressed(isPanelVisible: RadialLauncherController.shared.isVisible))
        }
        if Thread.isMainThread {
            cancel()
        } else {
            DispatchQueue.main.async(execute: cancel)
        }
    }

    static func modifierFlags(from cgFlags: CGEventFlags) -> NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if cgFlags.contains(.maskCommand) { flags.insert(.command) }
        if cgFlags.contains(.maskAlternate) { flags.insert(.option) }
        if cgFlags.contains(.maskControl) { flags.insert(.control) }
        if cgFlags.contains(.maskShift) { flags.insert(.shift) }
        return flags
    }

    // MARK: - Event Tap

    @discardableResult
    private func installEventTaps() -> Bool {
        removeEventTaps()
        // `.defaultTap` uses Accessibility permission (which KeyPilot requests),
        // whereas `.listenOnly` requires Input Monitoring and silently drops
        // events from other apps when Input Monitoring is not granted.
        guard PermissionService.isAccessibilityTrusted() else {
            return false
        }

        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let monitor = Unmanaged<RadialModifierHoldMonitor>.fromOpaque(userInfo).takeUnretainedValue()
            return monitor.handleCGEvent(type: type, event: event)
        }
        let userInfo = Unmanaged.passUnretained(self).toOpaque()

        let mask: CGEventMask =
            (1 << CGEventType.flagsChanged.rawValue) |
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.keyUp.rawValue) |
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.rightMouseDown.rawValue) |
            (1 << CGEventType.otherMouseDown.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: userInfo
        ) else {
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        eventTap = tap
        eventTapSource = source
        return true
    }

    private func removeEventTaps() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            eventTap = nil
        }
        if let source = eventTapSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            eventTapSource = nil
        }
    }

    private func handleCGEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        switch type {
        case .flagsChanged:
            let active = Self.modifierFlags(from: event.flags)
            handleFlagsChanged(active)
        case .keyDown:
            guard state.isHolding || state.triggeredForCurrentHold || RadialLauncherController.shared.isVisible else {
                return Unmanaged.passUnretained(event)
            }
            let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
            if !Self.modifierKeyCodes.contains(keyCode) {
                apply(state.handleOtherKeyPressed(isPanelVisible: RadialLauncherController.shared.isVisible))
            }
        case .keyUp:
            guard state.isHolding || state.triggeredForCurrentHold else {
                return Unmanaged.passUnretained(event)
            }
            let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
            if !Self.modifierKeyCodes.contains(keyCode) {
                apply(state.handleOtherKeyPressed(isPanelVisible: RadialLauncherController.shared.isVisible))
            }
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            guard state.isHolding && !state.triggeredForCurrentHold else {
                return Unmanaged.passUnretained(event)
            }
            apply(state.handleMouseDownBeforeShow())
        default:
            break
        }
        return Unmanaged.passUnretained(event)
    }

    // MARK: - NSEvent Fallback (when Accessibility permission is not yet granted)

    private func installNSEventMonitors() {
        removeNSEventMonitors()
        let mask: NSEvent.EventTypeMask = [.flagsChanged, .keyDown, .keyUp, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            DispatchQueue.main.async {
                self?.handleNSEvent(event)
            }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            self?.handleNSEvent(event)
            return event
        }
    }

    private func removeNSEventMonitors() {
        if let monitor = globalMonitor {
            NSEvent.removeMonitor(monitor)
            globalMonitor = nil
        }
        if let monitor = localMonitor {
            NSEvent.removeMonitor(monitor)
            localMonitor = nil
        }
    }

    private func handleNSEvent(_ event: NSEvent) {
        // Automatically upgrade to CGEventTap once Accessibility permission is granted.
        if eventTap == nil && targetModifier != 0 && installEventTaps() {
            removeNSEventMonitors()
        }

        if event.type != .flagsChanged {
            switch event.type {
            case .keyDown:
                apply(state.handleOtherKeyPressed(isPanelVisible: RadialLauncherController.shared.isVisible))
            case .keyUp:
                if state.isHolding || state.triggeredForCurrentHold {
                    apply(state.handleOtherKeyPressed(isPanelVisible: RadialLauncherController.shared.isVisible))
                }
            default:
                apply(state.handleMouseDownBeforeShow())
            }
            return
        }

        let active = event.modifierFlags.intersection([.command, .option, .control, .shift])
        handleFlagsChanged(active)
    }

    // MARK: - Hardware Key Poll (safety net only while holding target modifier)

    private func startKeyPoll() {
        keyPollTimer?.invalidate()
        let timer = Timer(timeInterval: 0.01, repeats: true) { [weak self] _ in
            guard let self else { return }
            guard self.state.isHolding || self.state.triggeredForCurrentHold else {
                self.stopKeyPoll()
                return
            }
            if Self.isAnyNonModifierKeyDown() {
                self.apply(self.state.handleOtherKeyPressed(isPanelVisible: RadialLauncherController.shared.isVisible))
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        keyPollTimer = timer
    }

    private func stopKeyPoll() {
        keyPollTimer?.invalidate()
        keyPollTimer = nil
    }

    // MARK: - State Machine Execution

    private func targetFlag() -> NSEvent.ModifierFlags {
        if targetModifier & UInt32(cmdKey) != 0 { return .command }
        if targetModifier & UInt32(optionKey) != 0 { return .option }
        if targetModifier & UInt32(controlKey) != 0 { return .control }
        if targetModifier & UInt32(shiftKey) != 0 { return .shift }
        return []
    }

    private func handleFlagsChanged(_ active: NSEvent.ModifierFlags) {
        let target = targetFlag()
        guard !target.isEmpty else { return }
        let targetDown = active.contains(target)
        let onlyTargetDown = (active == target)
        let action = state.handleFlagsChanged(
            onlyTargetDown: onlyTargetDown,
            targetDown: targetDown,
            mode: AppSettings.radialTriggerMode,
            isPanelVisible: RadialLauncherController.shared.isVisible
        )
        apply(action)
    }

    private func apply(_ action: RadialModifierHoldState.Action) {
        switch action {
        case .none:
            break
        case .startPendingHold:
            // Catch a key that went down in the same instant as the modifier.
            if Self.isAnyNonModifierKeyDown() {
                apply(state.handleOtherKeyPressed(isPanelVisible: RadialLauncherController.shared.isVisible))
                return
            }
            startKeyPoll()
            pendingShowWork?.cancel()
            pendingShowWork = nil
            if AppSettings.radialTriggerMode == .hold {
                let modifier = targetModifier
                let target = targetFlag()
                let work = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    let sessionActive = Self.modifierFlags(from: CGEventSource.flagsState(.combinedSessionState))
                    let hidActive = Self.modifierFlags(from: CGEventSource.flagsState(.hidSystemState))
                    let shouldShow = self.state.handleHoldTimerFired(
                        onlyTargetStillDown: sessionActive == target && hidActive == target,
                        anyOtherKeyDown: Self.isAnyNonModifierKeyDown()
                    )
                    guard shouldShow else {
                        self.stopKeyPoll()
                        return
                    }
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
        case .cancelHold(let dismissVisible):
            pendingShowWork?.cancel()
            pendingShowWork = nil
            stopKeyPoll()
            if dismissVisible {
                RadialLauncherController.shared.dismiss(animated: true)
            }
        case .releaseHold(let wasTriggered, let shouldToggle):
            pendingShowWork?.cancel()
            pendingShowWork = nil
            stopKeyPoll()
            if wasTriggered {
                RadialLauncherController.shared.handleHotKeyReleased()
            } else if shouldToggle {
                RadialLauncherController.shared.toggleAtMouseLocation()
            }
        }
    }
}
