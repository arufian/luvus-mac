import Foundation

/// Ratatui `Modifier` bits carried in `CellData.mods`.
public struct CellModifiers: OptionSet, Sendable, Hashable {
    public let rawValue: UInt16
    public init(rawValue: UInt16) { self.rawValue = rawValue }

    public static let bold = CellModifiers(rawValue: 1 << 0)
    public static let dim = CellModifiers(rawValue: 1 << 1)
    public static let italic = CellModifiers(rawValue: 1 << 2)
    public static let underlined = CellModifiers(rawValue: 1 << 3)
    public static let slowBlink = CellModifiers(rawValue: 1 << 4)
    public static let rapidBlink = CellModifiers(rawValue: 1 << 5)
    public static let reversed = CellModifiers(rawValue: 1 << 6)
    public static let hidden = CellModifiers(rawValue: 1 << 7)
    public static let crossedOut = CellModifiers(rawValue: 1 << 8)
}

/// A packed wire color (`pack` in `src/ipc/protocol.rs`).
public enum PackedColor: Equatable, Sendable {
    case reset
    case indexed(UInt8)
    case rgb(RGB)

    public init(_ packed: UInt32) {
        switch packed >> 24 {
        case 1: self = .indexed(UInt8(packed & 0xFF))
        case 2: self = .rgb(RGB(hex: packed & 0xFF_FFFF))
        default: self = .reset
        }
    }
}

/// Colors used for `Reset` and indexed cells, and answered to the server's
/// terminal color probe so Luvus themes adapt to them.
public struct Palette: Sendable, Hashable {
    public var foreground: RGB
    public var background: RGB
    /// ANSI 0–15.
    public var ansi: [RGB]

    public init(foreground: RGB, background: RGB, ansi: [RGB]) {
        precondition(ansi.count == 16)
        self.foreground = foreground
        self.background = background
        self.ansi = ansi
    }

    /// Default dark theme.
    public static let dark = Palette(
        foreground: RGB(hex: 0xCDD6F4),
        background: RGB(hex: 0x1E1E2E),
        ansi: [
            0x45475A, 0xF38BA8, 0xA6E3A1, 0xF9E2AF, 0x89B4FA, 0xF5C2E7, 0x94E2D5, 0xBAC2DE,
            0x585B70, 0xF38BA8, 0xA6E3A1, 0xF9E2AF, 0x89B4FA, 0xF5C2E7, 0x94E2D5, 0xA6ADC8,
        ].map { RGB(hex: $0) }
    )

    public var terminalColors: TerminalColors {
        TerminalColors(foreground: foreground, background: background, palette: ansi)
    }

    /// xterm-256 color for an index (ANSI from this palette, then the 6×6×6
    /// cube, then the 24-step gray ramp).
    public func indexed(_ index: UInt8) -> RGB {
        switch index {
        case 0..<16:
            return ansi[Int(index)]
        case 16..<232:
            let levels: [UInt8] = [0, 95, 135, 175, 215, 255]
            let value = Int(index) - 16
            return RGB(levels[value / 36], levels[(value / 6) % 6], levels[value % 6])
        default:
            let gray = UInt8(8 + 10 * (Int(index) - 232))
            return RGB(gray, gray, gray)
        }
    }

    /// Resolve a packed color. `Reset` maps to the default foreground or
    /// background depending on the slot.
    public func resolve(_ packed: UInt32, foreground isForeground: Bool) -> RGB {
        switch PackedColor(packed) {
        case .reset: return isForeground ? foreground : background
        case .indexed(let index): return indexed(index)
        case .rgb(let rgb): return rgb
        }
    }

    /// Final foreground/background for a cell after `REVERSED` and `HIDDEN`.
    public func cellColors(fg: UInt32, bg: UInt32, mods: UInt16) -> (fg: RGB, bg: RGB) {
        let modifiers = CellModifiers(rawValue: mods)
        var front = resolve(fg, foreground: true)
        var back = resolve(bg, foreground: false)
        if modifiers.contains(.reversed) { swap(&front, &back) }
        if modifiers.contains(.hidden) { front = back }
        return (front, back)
    }
}
