import Foundation

/// Binary client protocol version spoken by this app. Must equal
/// `PROTOCOL_VERSION` in `src/ipc/protocol.rs`; the fixture tests enforce it.
public let luvusProtocolVersion: UInt32 = 22

/// Versions this app can speak, preferred first. Protocol 20 (Luvus v0.14.x
/// releases) differs from 22 only in that frames carry no `cursor_style`.
public let supportedProtocolVersions: [UInt32] = [22, 20]

/// Whether frames in `version` carry `HostCursorStyle` (added in protocol 21).
func framesCarryCursorStyle(_ version: UInt32) -> Bool { version >= 21 }

// MARK: - crossterm 0.29 input types (serde shapes, encoded with bincode)

public struct KeyModifiers: OptionSet, Sendable, Hashable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    public static let shift = KeyModifiers(rawValue: 0b0000_0001)
    public static let control = KeyModifiers(rawValue: 0b0000_0010)
    public static let alt = KeyModifiers(rawValue: 0b0000_0100)
    public static let superKey = KeyModifiers(rawValue: 0b0000_1000)
    public static let hyper = KeyModifiers(rawValue: 0b0001_0000)
    public static let meta = KeyModifiers(rawValue: 0b0010_0000)
}

public struct KeyEventState: OptionSet, Sendable, Hashable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    public static let keypad = KeyEventState(rawValue: 0b0000_0001)
    public static let capsLock = KeyEventState(rawValue: 0b0000_0010)
    public static let numLock = KeyEventState(rawValue: 0b0000_0100)
}

public enum KeyEventKind: UInt32, Sendable, Hashable {
    case press = 0
    case `repeat` = 1
    case release = 2
}

/// `crossterm::event::KeyCode`, in declaration order. Media and modifier
/// key codes are never produced by this app and are omitted.
public enum KeyCode: Sendable, Hashable {
    case backspace, enter, left, right, up, down, home, end, pageUp, pageDown
    case tab, backTab, delete, insert
    case function(UInt8)
    case char(Character)
    case null, esc, capsLock, scrollLock, numLock, printScreen, pause, menu, keypadBegin

    var variantIndex: UInt32 {
        switch self {
        case .backspace: return 0
        case .enter: return 1
        case .left: return 2
        case .right: return 3
        case .up: return 4
        case .down: return 5
        case .home: return 6
        case .end: return 7
        case .pageUp: return 8
        case .pageDown: return 9
        case .tab: return 10
        case .backTab: return 11
        case .delete: return 12
        case .insert: return 13
        case .function: return 14
        case .char: return 15
        case .null: return 16
        case .esc: return 17
        case .capsLock: return 18
        case .scrollLock: return 19
        case .numLock: return 20
        case .printScreen: return 21
        case .pause: return 22
        case .menu: return 23
        case .keypadBegin: return 24
        }
    }
}

public struct KeyEvent: Sendable, Hashable {
    public var code: KeyCode
    public var modifiers: KeyModifiers
    public var kind: KeyEventKind
    public var state: KeyEventState

    public init(_ code: KeyCode, modifiers: KeyModifiers = [], kind: KeyEventKind = .press, state: KeyEventState = []) {
        self.code = code
        self.modifiers = modifiers
        self.kind = kind
        self.state = state
    }
}

public enum MouseButton: UInt32, Sendable, Hashable {
    case left = 0
    case right = 1
    case middle = 2
}

public enum MouseEventKind: Sendable, Hashable {
    case down(MouseButton)
    case up(MouseButton)
    case drag(MouseButton)
    case moved
    case scrollDown
    case scrollUp
    case scrollLeft
    case scrollRight
}

public struct MouseEvent: Sendable, Hashable {
    public var kind: MouseEventKind
    public var column: UInt16
    public var row: UInt16
    public var modifiers: KeyModifiers

    public init(kind: MouseEventKind, column: UInt16, row: UInt16, modifiers: KeyModifiers = []) {
        self.kind = kind
        self.column = column
        self.row = row
        self.modifiers = modifiers
    }
}

/// `TerminalColors` answered to the server's `Ready { probe_terminal: true }`.
public struct TerminalColors: Sendable, Hashable {
    public var foreground: RGB
    public var background: RGB
    public var palette: [RGB]

    public init(foreground: RGB, background: RGB, palette: [RGB]) {
        precondition(palette.count == 16, "terminal palette has 16 entries")
        self.foreground = foreground
        self.background = background
        self.palette = palette
    }
}

public struct RGB: Sendable, Hashable {
    public var r: UInt8
    public var g: UInt8
    public var b: UInt8

    public init(_ r: UInt8, _ g: UInt8, _ b: UInt8) {
        self.r = r
        self.g = g
        self.b = b
    }

    public init(hex: UInt32) {
        self.init(UInt8((hex >> 16) & 0xFF), UInt8((hex >> 8) & 0xFF), UInt8(hex & 0xFF))
    }
}

// MARK: - Client → server

public enum ClientMessage: Sendable, Hashable {
    case hello(version: UInt32, cols: UInt16, rows: UInt16)
    case key(KeyEvent)
    case mouse(MouseEvent)
    case paste(String)
    case clipboardImage([UInt8])
    case resize(cols: UInt16, rows: UInt16, cellWidthPx: UInt16, cellHeightPx: UInt16)
    case detach
    case terminalColors(TerminalColors?)
    case cellPixels(cellWidthPx: UInt16, cellHeightPx: UInt16)
    case healthCheck(nonce: UInt64)
    case clipboardSucceeded(receipt: UInt64)

    /// Variant index in `ClientMessage` of `src/ipc/protocol.rs`.
    var variantIndex: UInt32 {
        switch self {
        case .hello: return 0
        case .key: return 1
        case .mouse: return 2
        case .paste: return 3
        case .clipboardImage: return 4
        case .resize: return 5
        case .detach: return 11
        case .terminalColors: return 12
        case .cellPixels: return 13
        case .healthCheck: return 16
        case .clipboardSucceeded: return 17
        }
    }

    public func encoded() -> [UInt8] {
        var writer = BincodeWriter()
        writer.variant(variantIndex)
        switch self {
        case let .hello(version, cols, rows):
            writer.u32(version)
            writer.u16(cols)
            writer.u16(rows)
        case let .key(event):
            Self.encode(event, into: &writer)
        case let .mouse(event):
            Self.encode(event, into: &writer)
        case let .paste(text):
            writer.string(text)
        case let .clipboardImage(png):
            writer.byteSequence(png)
        case let .resize(cols, rows, cellWidthPx, cellHeightPx):
            writer.u16(cols)
            writer.u16(rows)
            writer.u16(cellWidthPx)
            writer.u16(cellHeightPx)
        case .detach:
            break
        case let .terminalColors(colors):
            writer.option(colors) { writer, colors in
                for rgb in [colors.foreground, colors.background] + colors.palette {
                    writer.u8(rgb.r)
                    writer.u8(rgb.g)
                    writer.u8(rgb.b)
                }
            }
        case let .cellPixels(cellWidthPx, cellHeightPx):
            writer.u16(cellWidthPx)
            writer.u16(cellHeightPx)
        case let .healthCheck(nonce):
            writer.u64(nonce)
        case let .clipboardSucceeded(receipt):
            writer.u64(receipt)
        }
        return writer.bytes
    }

    static func encode(_ event: KeyEvent, into writer: inout BincodeWriter) {
        writer.variant(event.code.variantIndex)
        switch event.code {
        case let .function(number): writer.u8(number)
        case let .char(character): writer.char(character)
        default: break
        }
        writer.u8(event.modifiers.rawValue)
        writer.variant(event.kind.rawValue)
        writer.u8(event.state.rawValue)
    }

    static func encode(_ event: MouseEvent, into writer: inout BincodeWriter) {
        switch event.kind {
        case let .down(button):
            writer.variant(0)
            writer.variant(button.rawValue)
        case let .up(button):
            writer.variant(1)
            writer.variant(button.rawValue)
        case let .drag(button):
            writer.variant(2)
            writer.variant(button.rawValue)
        case .moved: writer.variant(3)
        case .scrollDown: writer.variant(4)
        case .scrollUp: writer.variant(5)
        case .scrollLeft: writer.variant(6)
        case .scrollRight: writer.variant(7)
        }
        writer.u16(event.column)
        writer.u16(event.row)
        writer.u8(event.modifiers.rawValue)
    }
}

// MARK: - Server → client

public struct CursorStyle: Sendable, Hashable {
    /// 0 block, 1 underline, 2 beam.
    public var shape: UInt8
    public var blinking: Bool
    /// `0xRRGGBB` when the child set OSC 12.
    public var color: UInt32?
    public var explicit: Bool

    public init(shape: UInt8 = 0, blinking: Bool = false, color: UInt32? = nil, explicit: Bool = false) {
        self.shape = shape
        self.blinking = blinking
        self.color = color
        self.explicit = explicit
    }
}

public struct CellData: Sendable, Hashable {
    public var symbol: String
    public var fg: UInt32
    public var bg: UInt32
    public var mods: UInt16

    public init(symbol: String, fg: UInt32 = 0, bg: UInt32 = 0, mods: UInt16 = 0) {
        self.symbol = symbol
        self.fg = fg
        self.bg = bg
        self.mods = mods
    }
}

public struct FrameHyperlink: Sendable, Hashable {
    public var start: UInt32
    public var end: UInt32
    public var uri: String
}

public struct CursorPosition: Sendable, Hashable {
    public var column: UInt16
    public var row: UInt16

    public init(column: UInt16, row: UInt16) {
        self.column = column
        self.row = row
    }
}

public struct FrameData: Sendable, Hashable {
    public var width: UInt16
    public var height: UInt16
    public var cells: [CellData]
    public var hyperlinks: [FrameHyperlink]
    public var cursor: CursorPosition?
    public var cursorVisible: Bool
    public var cursorStyle: CursorStyle
}

public struct DiffRun: Sendable, Hashable {
    public var start: UInt32
    public var fg: UInt32
    public var bg: UInt32
    public var mods: UInt16
    public var symbols: [String]
}

public struct FrameDiff: Sendable, Hashable {
    public var width: UInt16
    public var height: UInt16
    public var runs: [DiffRun]
    public var cursor: CursorPosition?
    public var cursorVisible: Bool
    public var cursorStyle: CursorStyle
}

public enum ServerMessage: Sendable, Hashable {
    case welcome(version: UInt32, error: String?)
    case frame(FrameData)
    case frameDiff(FrameDiff)
    case notify(String)
    /// `SoundSignal.cue`: 0 done, 1 blocked. The style is chosen by the client.
    case sound(cue: UInt32)
    case clipboard(String)
    case openURL(String)
    case switchSession(name: String)
    case detach
    case serverShutdown(reason: String)
    case ready(probeTerminal: Bool)
    case preparedFrame(ticket: UInt64, frame: FrameData)
    case healthCheck(nonce: UInt64)
    case endpointIdentity(bootID: UInt64, session: String)
    case clipboardTracked(text: String, receipt: UInt64)
    /// A message a plain display client ignores (machine-aware shell data).
    case ignored(variant: UInt32)

    public static func decode(_ bytes: [UInt8], protocolVersion: UInt32 = luvusProtocolVersion) throws -> ServerMessage {
        let withStyle = framesCarryCursorStyle(protocolVersion)
        var reader = BincodeReader(bytes)
        let variant = try reader.variant()
        switch variant {
        case 0:
            let version = try reader.u32()
            let error = try reader.option { try $0.string() }
            return .welcome(version: version, error: error)
        case 2:
            return .frame(try decodeFrame(&reader, cursorStyle: withStyle))
        case 3:
            return .frameDiff(try decodeDiff(&reader, cursorStyle: withStyle))
        case 4:
            return .notify(try reader.string())
        case 5:
            return .sound(cue: try reader.variant())
        case 6:
            return .clipboard(try reader.string())
        case 7:
            return .openURL(try reader.string())
        case 8:
            return .switchSession(name: try reader.string())
        case 9:
            return .detach
        case 10:
            return .serverShutdown(reason: try reader.string())
        case 11:
            return .ready(probeTerminal: try reader.bool())
        case 16:
            let ticket = try reader.u64()
            return .preparedFrame(ticket: ticket, frame: try decodeFrame(&reader, cursorStyle: withStyle))
        case 17:
            return .healthCheck(nonce: try reader.u64())
        case 18:
            let bootID = try reader.u64()
            return .endpointIdentity(bootID: bootID, session: try reader.string())
        case 20:
            let text = try reader.string()
            return .clipboardTracked(text: text, receipt: try reader.u64())
        default:
            // 1 ShellSidebars, 12 ShellDock, 13 ShellWorkspaces, 14 OpenMachineSelector,
            // 15 OpenMachineCreate, 19 MachineCatalogChanged, and any future variant.
            // Messages are length-prefixed, so skipping the payload is safe.
            return .ignored(variant: variant)
        }
    }

    static func decodeCursor(_ reader: inout BincodeReader, cursorStyle: Bool) throws -> (CursorPosition?, Bool, CursorStyle) {
        let cursor = try reader.option { reader -> CursorPosition in
            let column = try reader.u16()
            return CursorPosition(column: column, row: try reader.u16())
        }
        let visible = try reader.bool()
        guard cursorStyle else { return (cursor, visible, CursorStyle()) }
        let shape = try reader.u8()
        let blinking = try reader.bool()
        let color = try reader.option { try $0.u32() }
        let explicit = try reader.bool()
        return (cursor, visible, CursorStyle(shape: shape, blinking: blinking, color: color, explicit: explicit))
    }

    static func decodeFrame(_ reader: inout BincodeReader, cursorStyle: Bool) throws -> FrameData {
        let width = try reader.u16()
        let height = try reader.u16()
        // A cell is at least four bytes: empty string length + three varints.
        let cells = try reader.sequence(minimumElementSize: 4) { reader -> CellData in
            let symbol = try reader.string()
            let fg = try reader.u32()
            let bg = try reader.u32()
            return CellData(symbol: symbol, fg: fg, bg: bg, mods: try reader.u16())
        }
        let hyperlinks = try reader.sequence(minimumElementSize: 3) { reader -> FrameHyperlink in
            let start = try reader.u32()
            let end = try reader.u32()
            return FrameHyperlink(start: start, end: end, uri: try reader.string())
        }
        let (cursor, visible, style) = try decodeCursor(&reader, cursorStyle: cursorStyle)
        return FrameData(
            width: width, height: height, cells: cells, hyperlinks: hyperlinks,
            cursor: cursor, cursorVisible: visible, cursorStyle: style
        )
    }

    static func decodeDiff(_ reader: inout BincodeReader, cursorStyle: Bool) throws -> FrameDiff {
        let width = try reader.u16()
        let height = try reader.u16()
        let runs = try reader.sequence(minimumElementSize: 5) { reader -> DiffRun in
            let start = try reader.u32()
            let fg = try reader.u32()
            let bg = try reader.u32()
            let mods = try reader.u16()
            let symbols = try reader.sequence { try $0.string() }
            return DiffRun(start: start, fg: fg, bg: bg, mods: mods, symbols: symbols)
        }
        let (cursor, visible, style) = try decodeCursor(&reader, cursorStyle: cursorStyle)
        return FrameDiff(
            width: width, height: height, runs: runs,
            cursor: cursor, cursorVisible: visible, cursorStyle: style
        )
    }
}
