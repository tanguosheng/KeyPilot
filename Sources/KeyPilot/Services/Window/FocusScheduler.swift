import AppKit

/// Runs focus changes off the hot-key path so minimizing is immediate even when
/// the next window belongs to a napping app on another display.
final class FocusScheduler {
    static let shared = FocusScheduler()

    private let queue = DispatchQueue(label: "local.tgs.keypilot.focus", qos: .userInteractive)
    private let lock = NSLock()
    private var generation: UInt64 = 0
    private var pendingWork: DispatchWorkItem?
    private var expectedActivations: [pid_t: Date] = [:]
    private var activationObserver: NSObjectProtocol?

    private init() {
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            self?.applicationDidActivate(notification)
        }
    }

    deinit {
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
        }
    }

    /// Focuses the frontmost remaining window after a short quiet period.
    func scheduleFrontWindowFocus() {
        lock.lock()
        generation &+= 1
        let gen = generation
        pendingWork?.cancel()
        lock.unlock()

        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isCurrent(gen) else { return }
            guard let target = MinimizedWindowStore.shared.cascadeCandidates(limit: 1).first else {
                self.finish(gen)
                return
            }
            self.markExpectedActivation(target.pid)
            AXHelper.focusWindow(pid: target.pid, frame: target.frame) { !self.isCurrent(gen) }
            self.finish(gen)
        }
        lock.lock()
        pendingWork = work
        lock.unlock()
        queue.asyncAfter(deadline: .now() + 0.16, execute: work)
    }

    func cancel() {
        lock.lock()
        generation &+= 1
        pendingWork?.cancel()
        pendingWork = nil
        lock.unlock()
    }

    /// True when the app was brought forward by the cascade itself rather than
    /// by the user switching to it.
    func wasActivatedByCascade(pid: pid_t) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        pruneExpectedActivationsLocked()
        return expectedActivations[pid] != nil
    }

    private func isCurrent(_ gen: UInt64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return generation == gen
    }

    private func finish(_ gen: UInt64) {
        lock.lock()
        if generation == gen {
            pendingWork = nil
        }
        lock.unlock()
    }

    private func pruneExpectedActivationsLocked() {
        let now = Date()
        expectedActivations = expectedActivations.filter { $0.value > now }
    }

    private func markExpectedActivation(_ pid: pid_t) {
        lock.lock()
        pruneExpectedActivationsLocked()
        expectedActivations[pid] = Date().addingTimeInterval(1.0)
        lock.unlock()
    }

    private func isExpectedActivation(_ pid: pid_t) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let deadline = expectedActivations[pid], deadline > Date() else {
            expectedActivations[pid] = nil
            return false
        }
        return true
    }

    private func applicationDidActivate(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        if app.bundleIdentifier == AppIdentifiers.finderBundleID { return }
        if isExpectedActivation(app.processIdentifier) { return }
        cancel()
    }
}
