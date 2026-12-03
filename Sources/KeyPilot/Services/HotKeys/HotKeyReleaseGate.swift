import CoreGraphics
import Foundation

/// One physical press must produce one action. A second event can follow while
/// the key is still down (held-key repeat, key chatter, or a duplicate
/// delivery); those are swallowed. The gate re-arms on the Carbon release event
/// and, as a fallback, once a short poll sees the physical key up.
final class HotKeyReleaseGate {
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "local.tgs.keypilot.keyrelease", qos: .userInteractive)
    private var isReady = true
    private var lastAccepted: UInt64 = 0
    private var generation: UInt64 = 0
    private var timer: DispatchSourceTimer?

    private let minimumInterval: UInt64 = 80_000_000
    private let pollInterval = DispatchTimeInterval.milliseconds(10)

    /// Returns true once per physical key press.
    func consume(keyCode: UInt32) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let now = DispatchTime.now().uptimeNanoseconds
        guard isReady, now &- lastAccepted >= minimumInterval else { return false }
        isReady = false
        lastAccepted = now
        generation &+= 1
        startPollingLocked(keyCode: keyCode, generation: generation)
        return true
    }

    /// Re-arms from the Carbon release event, which is authoritative.
    func rearm() {
        lock.lock()
        isReady = true
        generation &+= 1
        timer?.cancel()
        timer = nil
        lock.unlock()
    }

    private func startPollingLocked(keyCode: UInt32, generation: UInt64) {
        timer?.cancel()
        let poll = DispatchSource.makeTimerSource(queue: queue)
        poll.schedule(deadline: .now() + pollInterval, repeating: pollInterval)
        poll.setEventHandler { [weak self] in
            guard let self else { return }
            guard !CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(keyCode)) else { return }
            self.lock.lock()
            if self.generation == generation {
                self.isReady = true
                self.timer?.cancel()
                self.timer = nil
            }
            self.lock.unlock()
        }
        timer = poll
        poll.resume()
    }
}
