import Foundation

/// Windows minimized a moment ago. A rapid second press must not pick the same
/// window again while its minimize animation is still on screen.
final class MinimizedWindowStore {
    static let shared = MinimizedWindowStore()

    private struct Entry {
        let pid: pid_t
        let frame: CGRect
        let date: Date
    }

    private let lock = NSLock()
    private var entries: [Entry] = []
    private let lifetime: TimeInterval = 1.5
    /// Kept short so switching back with Cmd+Tab right after minimizing still
    /// restores; the held-modifier guard covers the longer Cmd+Esc gesture.
    private let restoreSuppression: TimeInterval = 0.6

    private init() {}

    func record(pid: pid_t, frame: CGRect) {
        lock.lock()
        pruneLocked()
        entries.append(Entry(pid: pid, frame: frame, date: Date()))
        lock.unlock()
    }

    func contains(pid: pid_t, frame: CGRect) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        pruneLocked()
        return entries.contains { $0.pid == pid && AXHelper.framesMatch($0.frame, frame) }
    }

    /// True when this app had a window minimized by the cascade just now.
    func hasRecentMinimization(pid: pid_t) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        pruneLocked()
        let cutoff = Date().addingTimeInterval(-restoreSuppression)
        return entries.contains { $0.pid == pid && $0.date > cutoff }
    }

    /// Front-to-back on-screen windows that can still take part in the cascade.
    func cascadeCandidates(limit: Int) -> [OnScreenWindowInfo] {
        var result: [OnScreenWindowInfo] = []
        for info in AXHelper.onScreenWindows() where info.pid != getpid() {
            if contains(pid: info.pid, frame: info.frame) { continue }
            result.append(info)
            if result.count == limit { break }
        }
        return result
    }

    private func pruneLocked() {
        let now = Date()
        entries.removeAll { now.timeIntervalSince($0.date) > lifetime }
    }
}
