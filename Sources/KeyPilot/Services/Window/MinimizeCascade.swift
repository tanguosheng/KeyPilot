import ApplicationServices

/// Minimizes the frontmost window on a serial background queue so the hot key
/// returns immediately even if an app is slow to respond to AX calls.
final class MinimizeCascade {
    static let shared = MinimizeCascade()

    private let queue = DispatchQueue(label: "local.tgs.keypilot.minimize", qos: .userInteractive)
    private let lock = NSLock()
    private var generation: UInt64 = 0

    private init() {}

    func request() {
        guard PermissionService.isAccessibilityTrusted() else {
            PermissionService.showAccessibilityAlertIfNeeded()
            return
        }
        lock.lock()
        let gen = generation
        lock.unlock()
        queue.async {
            guard self.isCurrent(gen) else { return }
            self.minimizeFrontWindow(generation: gen)
        }
    }

    func cancel() {
        lock.lock()
        generation &+= 1
        lock.unlock()
    }

    private func isCurrent(_ gen: UInt64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return generation == gen
    }

    private func minimizeFrontWindow(generation: UInt64) {
        guard let candidate = MinimizedWindowStore.shared.cascadeCandidates(limit: 1).first else {
            FocusScheduler.shared.cancel()
            return
        }

        // The frame from the window server can lag a window that is still
        // animating, so retry the same window once before giving up.
        for attempt in 0..<2 {
            if attempt > 0 { usleep(60_000) }
            guard isCurrent(generation) else { return }
            guard let match = AXHelper.resolveWindow(pid: candidate.pid, frame: candidate.frame) else { continue }
            guard isCurrent(generation) else { return }
            guard AXUIElementSetAttributeValue(match.window,
                                               kAXMinimizedAttribute as CFString,
                                               kCFBooleanTrue) == .success else { continue }
            MinimizedWindowStore.shared.record(pid: candidate.pid, frame: match.frame)
            FocusScheduler.shared.scheduleFrontWindowFocus()
            return
        }
        FocusScheduler.shared.cancel()
    }
}
