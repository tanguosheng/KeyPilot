import AppKit
import ApplicationServices

struct OnScreenWindowInfo {
    let pid: pid_t
    let frame: CGRect
}

struct DisplayBounds {
    let id: CGDirectDisplayID
    let bounds: CGRect
}

enum AXHelper {
    static func copyAttribute(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return value
    }

    static func windowFrame(_ window: AXUIElement) -> CGRect? {
        guard let positionValue = copyAttribute(window, kAXPositionAttribute as String),
              let sizeValue = copyAttribute(window, kAXSizeAttribute as String),
              CFGetTypeID(positionValue) == AXValueGetTypeID(),
              CFGetTypeID(sizeValue) == AXValueGetTypeID() else {
            return nil
        }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(unsafeBitCast(positionValue, to: AXValue.self), .cgPoint, &point),
              AXValueGetValue(unsafeBitCast(sizeValue, to: AXValue.self), .cgSize, &size) else {
            return nil
        }
        return CGRect(origin: point, size: size)
    }

    static func framesMatch(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.origin.x - b.origin.x) <= 3 &&
            abs(a.origin.y - b.origin.y) <= 3 &&
            abs(a.size.width - b.size.width) <= 3 &&
            abs(a.size.height - b.size.height) <= 3
    }

    static func isMinimized(_ window: AXUIElement) -> Bool {
        guard let value = copyAttribute(window, kAXMinimizedAttribute as String) else { return false }
        return (value as? Bool) ?? false
    }

    /// All normal on-screen windows in the current space, ordered front to back.
    static func onScreenWindows() -> [OnScreenWindowInfo] {
        guard let infos = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return []
        }
        var result: [OnScreenWindowInfo] = []
        for info in infos {
            guard let owner = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue, layer == 0,
                  let boundsDictionary = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDictionary as CFDictionary) else {
                continue
            }
            result.append(OnScreenWindowInfo(pid: owner, frame: bounds))
        }
        return result
    }

    static func activeDisplays() -> [DisplayBounds] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return [] }
        return ids.prefix(Int(count)).map { DisplayBounds(id: $0, bounds: CGDisplayBounds($0)) }
    }

    static func squaredDistance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = a.x - b.x
        let dy = a.y - b.y
        return dx * dx + dy * dy
    }

    static func displayID(for frame: CGRect, in displays: [DisplayBounds]) -> CGDirectDisplayID? {
        guard !displays.isEmpty else { return nil }

        var bestID: CGDirectDisplayID?
        var bestArea: CGFloat = 0
        for display in displays {
            let intersection = frame.intersection(display.bounds)
            guard !intersection.isNull else { continue }
            let area = intersection.width * intersection.height
            if area > bestArea {
                bestArea = area
                bestID = display.id
            }
        }
        if let bestID, bestArea > 0 {
            return bestID
        }

        let center = CGPoint(x: frame.midX, y: frame.midY)
        return displays.min { a, b in
            squaredDistance(CGPoint(x: a.bounds.midX, y: a.bounds.midY), center) <
                squaredDistance(CGPoint(x: b.bounds.midX, y: b.bounds.midY), center)
        }?.id
    }

    static func isFrontmost(_ pid: pid_t) -> Bool {
        NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
    }

    static func focusedFrame(of appElement: AXUIElement) -> CGRect? {
        guard let value = copyAttribute(appElement, kAXFocusedWindowAttribute as String),
              CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return windowFrame(unsafeBitCast(value, to: AXUIElement.self))
    }

    static func resolveWindow(pid: pid_t, frame: CGRect) -> (window: AXUIElement, frame: CGRect)? {
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, 1.0)

        // Check the app's focused window first to avoid walking every window on the hot-key path.
        if let value = copyAttribute(appElement, kAXFocusedWindowAttribute as String),
           CFGetTypeID(value) == AXUIElementGetTypeID() {
            let focused = unsafeBitCast(value, to: AXUIElement.self)
            if !isMinimized(focused), let rect = windowFrame(focused), framesMatch(rect, frame) {
                return (focused, rect)
            }
        }

        let windows = (copyAttribute(appElement, kAXWindowsAttribute as String) as? [AXUIElement]) ?? []
        for window in windows {
            guard !isMinimized(window), let rect = windowFrame(window), framesMatch(rect, frame) else { continue }
            return (window, rect)
        }
        return nil
    }

    /// Finds the window closest to `frame`. The app is activated first, which can
    /// briefly cause `kAXWindowsAttribute` to return nothing while it wakes from App Nap.
    static func matchingWindow(in appElement: AXUIElement,
                               for frame: CGRect,
                               isCancelled: () -> Bool) -> AXUIElement? {
        let targetCenter = CGPoint(x: frame.midX, y: frame.midY)
        let displays = activeDisplays()
        let targetDisplay = displayID(for: frame, in: displays)

        for attempt in 0..<6 {
            if isCancelled() { return nil }
            let windows = (copyAttribute(appElement, kAXWindowsAttribute as String) as? [AXUIElement]) ?? []
            var closest: AXUIElement?
            var closestDistance = CGFloat.greatestFiniteMagnitude
            for window in windows {
                if isMinimized(window) { continue }
                guard let rect = windowFrame(window) else { continue }
                if framesMatch(rect, frame) { return window }
                if let targetDisplay, displayID(for: rect, in: displays) != targetDisplay { continue }
                let distance = squaredDistance(CGPoint(x: rect.midX, y: rect.midY), targetCenter)
                if distance < closestDistance {
                    closestDistance = distance
                    closest = window
                }
            }
            if let closest { return closest }
            if attempt < 5 { usleep(30_000) }
        }
        return nil
    }

    static func focusWindow(pid: pid_t, frame: CGRect, isCancelled: () -> Bool) {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return }

        if !isFrontmost(pid) {
            app.activate(options: [])
            for _ in 0..<10 {
                if isCancelled() || isFrontmost(pid) { break }
                usleep(20_000)
            }
        }
        if isCancelled() { return }

        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, 1.0)

        if let focused = focusedFrame(of: appElement), framesMatch(focused, frame) {
            return
        }

        if let window = matchingWindow(in: appElement, for: frame, isCancelled: isCancelled) {
            AXUIElementPerformAction(window, kAXRaiseAction as CFString)
            AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
            return
        }

        // Fallback: if AX refuses to report windows, re-activating still brings
        // the app forward so the user isn't left without focus.
        if !isCancelled() {
            app.activate(options: [])
        }
    }
}
