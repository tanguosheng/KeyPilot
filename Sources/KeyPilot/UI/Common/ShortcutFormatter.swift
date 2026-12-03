import Carbon
import Foundation

enum ShortcutFormatter {
    private static let functionKeyNames: [Int: String] = [
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5",
        kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10",
        kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15",
        kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
    ]

    static func isFunctionKey(_ keyCode: UInt32) -> Bool {
        functionKeyNames[Int(keyCode)] != nil
    }

    static func layoutCharacter(for keyCode: UInt32) -> String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
            return nil
        }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        return data.withUnsafeBytes { raw -> String? in
            guard let layout = raw.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return nil }
            var deadKeyState: UInt32 = 0
            var length = 0
            var characters = [UniChar](repeating: 0, count: 8)
            let status = UCKeyTranslate(
                layout,
                UInt16(keyCode),
                UInt16(kUCKeyActionDisplay),
                0,
                UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysBit),
                &deadKeyState,
                characters.count,
                &length,
                &characters
            )
            guard status == noErr, length > 0 else { return nil }
            return String(utf16CodeUnits: characters, count: length)
        }
    }

    static func keyName(for keyCode: UInt32) -> String {
        switch Int(keyCode) {
        case kVK_Escape: return "esc"
        case kVK_Return: return "return"
        case kVK_ANSI_KeypadEnter: return "enter"
        case kVK_Tab: return "tab"
        case kVK_Space: return "space"
        case kVK_Delete: return "delete"
        case kVK_ForwardDelete: return "forward delete"
        case kVK_Home: return "home"
        case kVK_End: return "end"
        case kVK_PageUp: return "page up"
        case kVK_PageDown: return "page down"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        default:
            if let name = functionKeyNames[Int(keyCode)] { return name }
            return layoutCharacter(for: keyCode)?.uppercased() ?? "键码 \(keyCode)"
        }
    }

    static func modifierSymbols(_ modifiers: UInt32) -> String {
        var symbols = ""
        if modifiers & UInt32(controlKey) != 0 { symbols += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { symbols += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { symbols += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { symbols += "⌘" }
        return symbols
    }

    static func description(keyCode: UInt32, modifiers: UInt32) -> String {
        if keyCode == HotKeyConstants.modifierOnlyKeyCode {
            return modifierSymbols(modifiers)
        }
        return modifierSymbols(modifiers) + keyName(for: keyCode)
    }

    /// Shortcut label for the trigger hint: modifier glyphs and the key rendered
    /// in one font, so the whole string stays visually even.
    static func hudText(keyCode: UInt32, modifiers: UInt32) -> String {
        let symbols = modifierSymbols(modifiers)
        if keyCode == HotKeyConstants.modifierOnlyKeyCode {
            return symbols
        }
        let key = keyName(for: keyCode)
        return symbols.isEmpty ? key : "\(symbols) \(key)"
    }
}
