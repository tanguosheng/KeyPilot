import Carbon
import CoreGraphics
import Foundation

private enum ShowDesktopHotKey {
    private typealias GetValueFn = @convention(c) (Int32,
                                                  UnsafeMutablePointer<UInt16>,
                                                  UnsafeMutablePointer<UInt16>,
                                                  UnsafeMutablePointer<UInt32>) -> Int32

    private static let getValue: GetValueFn? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
              let symbol = dlsym(handle, "CGSGetSymbolicHotKeyValue") else { return nil }
        return unsafeBitCast(symbol, to: GetValueFn.self)
    }()

    /// Key code and modifier flags currently bound to Show Desktop (symbolic hot key 36).
    static var binding: (keyCode: CGKeyCode, flags: CGEventFlags) {
        if let getValue {
            var keyEquivalent: UInt16 = 0
            var keyCode: UInt16 = 0
            var modifiers: UInt32 = 0
            if getValue(36, &keyEquivalent, &keyCode, &modifiers) == 0,
               keyCode != 0, keyCode != 0xFFFF {
                return (CGKeyCode(keyCode), CGEventFlags(rawValue: UInt64(modifiers)))
            }
        }
        // Fallback: the system default binding, fn + F11.
        return (CGKeyCode(kVK_F11), .maskSecondaryFn)
    }
}

final class DesktopToggle {
    static let shared = DesktopToggle()

    private var lastAction = Date.distantPast

    private init() {}

    func toggle() {
        guard PermissionService.isAccessibilityTrusted() else {
            PermissionService.showAccessibilityAlertIfNeeded()
            return
        }
        // Debounce key auto-repeat.
        guard Date().timeIntervalSince(lastAction) > 0.25 else { return }
        lastAction = Date()

        // Cmd+D takes over focus handling; stop any pending Cmd+Esc focus switch.
        MinimizeCascade.shared.cancel()
        FocusScheduler.shared.cancel()

        DispatchQueue.main.async {
            let binding = ShowDesktopHotKey.binding
            guard let down = CGEvent(keyboardEventSource: nil,
                                     virtualKey: binding.keyCode,
                                     keyDown: true),
                  let up = CGEvent(keyboardEventSource: nil,
                                   virtualKey: binding.keyCode,
                                   keyDown: false) else { return }
            let heldFlags = up.flags
            down.flags = binding.flags
            up.flags = heldFlags
            down.post(tap: .cgSessionEventTap)
            up.post(tap: .cgSessionEventTap)
        }
    }
}
