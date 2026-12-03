import AppKit

enum MediaKey: UInt32 {
    case volumeUp = 0       // NX_KEYTYPE_SOUND_UP (F12)
    case volumeDown = 1     // NX_KEYTYPE_SOUND_DOWN (F11)
    case mute = 7           // NX_KEYTYPE_MUTE (F10)
    case playPause = 16     // NX_KEYTYPE_PLAY (F8)
    case nextTrack = 19     // NX_KEYTYPE_FAST (F9)
    case previousTrack = 20 // NX_KEYTYPE_REWIND (F7)
}

enum MediaKeyService {
    static func send(_ key: MediaKey) {
        guard PermissionService.isAccessibilityTrusted() else {
            PermissionService.showAccessibilityAlertIfNeeded()
            return
        }
        DispatchQueue.main.async {
            postEvent(key, keyDown: true)
            postEvent(key, keyDown: false)
        }
    }

    private static func postEvent(_ key: MediaKey, keyDown: Bool) {
        let stateFlag: UInt32 = keyDown ? 0x0a00 : 0x0b00
        let data1 = Int((key.rawValue << 16) | stateFlag)
        guard let event = NSEvent.otherEvent(
            with: .systemDefined,
            location: .zero,
            modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(stateFlag)),
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            subtype: 8,
            data1: data1,
            data2: -1
        ) else { return }
        event.cgEvent?.post(tap: .cghidEventTap)
    }
}
