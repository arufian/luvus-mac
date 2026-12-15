import Foundation

/// Modifier state of a macOS key event, independent of AppKit so the
/// translation table is unit-testable.
public struct HostModifiers: OptionSet, Sendable, Hashable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    public static let shift = HostModifiers(rawValue: 1 << 0)
    public static let control = HostModifiers(rawValue: 1 << 1)
    public static let option = HostModifiers(rawValue: 1 << 2)
    public static let command = HostModifiers(rawValue: 1 << 3)
}

/// Translates macOS key events into crossterm `KeyEvent`s the way the TUI
/// client receives them from a terminal with the kitty keyboard protocol
/// (`DISAMBIGUATE_ESCAPE_CODES | REPORT_EVENT_TYPES`). Option acts as Alt.
public enum KeyTranslator {
    /// macOS virtual key codes (Carbon `kVK_*`).
    public enum VirtualKey {
        public static let returnKey: UInt16 = 36
        public static let tab: UInt16 = 48
        public static let space: UInt16 = 49
        public static let delete: UInt16 = 51
        public static let escape: UInt16 = 53
        public static let keypadEnter: UInt16 = 76
        public static let help: UInt16 = 114
        public static let home: UInt16 = 115
        public static let pageUp: UInt16 = 116
        public static let forwardDelete: UInt16 = 117
        public static let end: UInt16 = 119
        public static let pageDown: UInt16 = 121
        public static let leftArrow: UInt16 = 123
        public static let rightArrow: UInt16 = 124
        public static let downArrow: UInt16 = 125
        public static let upArrow: UInt16 = 126
    }

    static let functionKeys: [UInt16: UInt8] = [
        122: 1, 120: 2, 99: 3, 118: 4, 96: 5, 97: 6, 98: 7, 100: 8, 101: 9, 109: 10,
        103: 11, 111: 12, 105: 13, 107: 14, 113: 15, 106: 16, 64: 17, 79: 18, 80: 19, 90: 20,
    ]

    static let specialKeys: [UInt16: KeyCode] = [
        VirtualKey.returnKey: .enter,
        VirtualKey.keypadEnter: .enter,
        VirtualKey.tab: .tab,
        VirtualKey.delete: .backspace,
        VirtualKey.escape: .esc,
        VirtualKey.help: .insert,
        VirtualKey.home: .home,
        VirtualKey.pageUp: .pageUp,
        VirtualKey.forwardDelete: .delete,
        VirtualKey.end: .end,
        VirtualKey.pageDown: .pageDown,
        VirtualKey.leftArrow: .left,
        VirtualKey.rightArrow: .right,
        VirtualKey.downArrow: .down,
        VirtualKey.upArrow: .up,
    ]

    public static func crosstermModifiers(_ host: HostModifiers) -> KeyModifiers {
        var modifiers: KeyModifiers = []
        if host.contains(.shift) { modifiers.insert(.shift) }
        if host.contains(.control) { modifiers.insert(.control) }
        if host.contains(.option) { modifiers.insert(.alt) }
        if host.contains(.command) { modifiers.insert(.superKey) }
        return modifiers
    }

    /// True for keys that must bypass the input method: named keys and any
    /// chord with Control, Option or Command. Plain and Shift-only printable
    /// keys go through IME/dead-key composition instead.
    public static func bypassesTextInput(keyCode: UInt16, modifiers: HostModifiers) -> Bool {
        if specialKeys[keyCode] != nil || functionKeys[keyCode] != nil { return true }
        return !modifiers.isDisjoint(with: [.control, .option, .command])
    }

    /// Translate one key-down. `charactersIgnoringModifiers` is AppKit's value
    /// (Shift still applied). Returns nil for keys with no crossterm meaning.
    public static func translate(
        keyCode: UInt16,
        charactersIgnoringModifiers: String?,
        modifiers host: HostModifiers,
        isRepeat: Bool = false
    ) -> KeyEvent? {
        var modifiers = crosstermModifiers(host)
        let kind: KeyEventKind = isRepeat ? .repeat : .press
        if let number = functionKeys[keyCode] {
            return KeyEvent(.function(number), modifiers: modifiers, kind: kind)
        }
        if var code = specialKeys[keyCode] {
            if code == .tab && host.contains(.shift) { code = .backTab }
            return KeyEvent(code, modifiers: modifiers, kind: kind)
        }
        guard let scalar = charactersIgnoringModifiers?.unicodeScalars.first,
              charactersIgnoringModifiers?.unicodeScalars.count == 1
        else { return nil }
        // AppKit reports function-key glyphs in the private-use range.
        if (0xF700...0xF8FF).contains(scalar.value) { return nil }
        var character = Character(scalar)
        if host.contains(.control), !host.contains(.shift), character.isUppercase {
            // Caps Lock with Control: report the base key like a terminal does.
            character = Character(character.lowercased())
        }
        if !host.contains(.shift), character.isUppercase, character.isLetter {
            // Caps Lock without Shift: crossterm reports uppercase letters with SHIFT.
            modifiers.insert(.shift)
        }
        return KeyEvent(.char(character), modifiers: modifiers, kind: kind)
    }

    /// Key events for committed text (typing, IME commit, dead keys).
    public static func textEvents(_ text: String) -> [KeyEvent] {
        text.unicodeScalars.map { scalar -> KeyEvent in
            switch scalar {
            case "\r", "\n": return KeyEvent(.enter)
            case "\t": return KeyEvent(.tab)
            default:
                let character = Character(scalar)
                let shifted = character.isLetter && character.isUppercase
                return KeyEvent(.char(character), modifiers: shifted ? .shift : [])
            }
        }
    }
}
