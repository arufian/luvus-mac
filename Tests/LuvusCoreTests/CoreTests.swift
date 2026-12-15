import Foundation
import Testing
@testable import LuvusCore

@Suite("Bincode primitives")
struct BincodeTests {
    @Test(arguments: [
        (UInt64(0), [UInt8(0)]),
        (UInt64(250), [UInt8(250)]),
        (UInt64(251), [UInt8(251), 251, 0]),
        (UInt64(65535), [UInt8(251), 255, 255]),
        (UInt64(65536), [UInt8(252), 0, 0, 1, 0]),
        (UInt64(UInt32.max), [UInt8(252), 255, 255, 255, 255]),
        (UInt64(UInt32.max) + 1, [UInt8(253), 0, 0, 0, 0, 1, 0, 0, 0]),
    ] as [(UInt64, [UInt8])])
    func varintRoundTrip(value: UInt64, bytes: [UInt8]) throws {
        var writer = BincodeWriter()
        writer.varint(value)
        #expect(writer.bytes == bytes)
        var reader = BincodeReader(bytes)
        #expect(try reader.varint() == value)
        #expect(reader.isAtEnd)
    }

    @Test func stringAndOption() throws {
        var writer = BincodeWriter()
        writer.string("雪")
        writer.option(Optional<UInt32>.none) { $0.u32($1) }
        writer.option(Optional<UInt32>.some(300)) { $0.u32($1) }
        var reader = BincodeReader(writer.bytes)
        #expect(try reader.string() == "雪")
        #expect(try reader.option { try $0.u32() } == nil)
        #expect(try reader.option { try $0.u32() } == 300)
    }

    @Test func rejectsCorruptInput() {
        var truncated = BincodeReader([251, 1])
        #expect(throws: BincodeError.unexpectedEnd) { try truncated.varint() }
        var badBool = BincodeReader([2])
        #expect(throws: BincodeError.invalidBool(2)) { try badBool.bool() }
        var hugeLength = BincodeReader([252, 255, 255, 255, 127])
        #expect(throws: BincodeError.lengthLimit(0x7FFF_FFFF)) { try hugeLength.string() }
        var narrow = BincodeReader([252, 0, 0, 1, 0])
        #expect(throws: BincodeError.integerOverflow) { try narrow.u16() }
    }

    @Test func unknownServerVariantIsIgnored() throws {
        #expect(try ServerMessage.decode([99, 1, 2, 3]) == .ignored(variant: 99))
    }
}

@Suite("Framing")
struct FramingTests {
    @Test func streamDecoderSplitsPayloads() throws {
        var decoder = Framing.StreamDecoder()
        let stream = Framing.frame([1, 2, 3]) + Framing.frame([]) + Framing.frame([9])
        decoder.append(stream.prefix(5))
        #expect(try decoder.next() == nil)
        decoder.append(stream.dropFirst(5))
        #expect(try decoder.next() == [1, 2, 3])
        #expect(try decoder.next() == [])
        #expect(try decoder.next() == [9])
        #expect(try decoder.next() == nil)
    }

    @Test func rejectsOversizedFrames() {
        let length = UInt32(Framing.maxFrame + 1)
        let prefix = withUnsafeBytes(of: length.littleEndian) { Array($0) }
        #expect(throws: Framing.FramingError.frameTooLarge(Framing.maxFrame + 1)) {
            try Framing.payloadLength(prefix: prefix)
        }
    }
}

@Suite("Terminal grid")
struct TerminalGridTests {
    static func frame(_ rows: [String], cursor: CursorPosition? = nil) -> FrameData {
        let width = rows.first?.count ?? 0
        let cells = rows.flatMap { row in row.map { CellData(symbol: String($0)) } }
        return FrameData(
            width: UInt16(width), height: UInt16(rows.count), cells: cells, hyperlinks: [],
            cursor: cursor, cursorVisible: cursor != nil, cursorStyle: CursorStyle()
        )
    }

    @Test func fullFrameReplacesEverything() {
        var grid = TerminalGrid()
        #expect(grid.apply(Self.frame(["ab", "cd"])) == .all)
        #expect(grid.text == "ab\ncd")
        #expect(grid.cell(column: 1, row: 1)?.symbol == "d")
        #expect(grid.cell(column: 2, row: 0) == nil)
    }

    @Test func diffPatchesCellsAndReportsRows() {
        var grid = TerminalGrid(frame: Self.frame(["abc", "def", "ghi"]))
        let diff = FrameDiff(
            width: 3, height: 3,
            runs: [DiffRun(start: 2, fg: 0, bg: 0, mods: 0, symbols: ["X", "Y"]),
                   DiffRun(start: 8, fg: (2 << 24) | 0xFF0000, bg: 0, mods: 1, symbols: ["Z"])],
            cursor: nil, cursorVisible: false, cursorStyle: CursorStyle()
        )
        #expect(grid.apply(diff) == .rows(IndexSet([0, 1, 2])))
        #expect(grid.text == "abX\nYef\nghZ")
        #expect(grid.cell(column: 2, row: 2)?.mods == 1)
    }

    @Test func cursorMoveDirtiesOldAndNewRows() {
        var grid = TerminalGrid(frame: Self.frame(["a", "b", "c"], cursor: CursorPosition(column: 0, row: 0)))
        let diff = FrameDiff(
            width: 1, height: 3, runs: [],
            cursor: CursorPosition(column: 0, row: 2), cursorVisible: true, cursorStyle: CursorStyle()
        )
        #expect(grid.apply(diff) == .rows(IndexSet([0, 2])))
        #expect(grid.cursor == CursorPosition(column: 0, row: 2))
    }

    @Test func mismatchedDiffIsIgnoredAndOutOfRangeRunsAreClipped() {
        var grid = TerminalGrid(frame: Self.frame(["ab"]))
        let wrongSize = FrameDiff(width: 5, height: 5, runs: [DiffRun(start: 0, fg: 0, bg: 0, mods: 0, symbols: ["Q"])],
                                  cursor: nil, cursorVisible: false, cursorStyle: CursorStyle())
        #expect(grid.apply(wrongSize) == .rows(IndexSet()))
        #expect(grid.text == "ab")
        let overflow = FrameDiff(width: 2, height: 1, runs: [DiffRun(start: 1, fg: 0, bg: 0, mods: 0, symbols: ["X", "Y", "Z"])],
                                 cursor: nil, cursorVisible: false, cursorStyle: CursorStyle())
        grid.apply(overflow)
        #expect(grid.text == "aX")
    }

    @Test func malformedFrameIsPadded() {
        var grid = TerminalGrid()
        grid.apply(FrameData(width: 2, height: 2, cells: [CellData(symbol: "a")], hyperlinks: [],
                             cursor: nil, cursorVisible: false, cursorStyle: CursorStyle()))
        #expect(grid.cells.count == 4)
    }
}

@Suite("Palette")
struct PaletteTests {
    let palette = Palette.dark

    @Test func resolvesPackedColors() {
        #expect(palette.resolve(0, foreground: true) == palette.foreground)
        #expect(palette.resolve(0, foreground: false) == palette.background)
        #expect(palette.resolve((1 << 24) | 1, foreground: true) == palette.ansi[1])
        #expect(palette.resolve((2 << 24) | 0x102030, foreground: true) == RGB(0x10, 0x20, 0x30))
    }

    @Test func xterm256() {
        #expect(palette.indexed(16) == RGB(0, 0, 0))
        #expect(palette.indexed(196) == RGB(255, 0, 0))
        #expect(palette.indexed(231) == RGB(255, 255, 255))
        #expect(palette.indexed(232) == RGB(8, 8, 8))
        #expect(palette.indexed(255) == RGB(238, 238, 238))
    }

    @Test func reversedAndHidden() {
        let red = (2 << 24) | UInt32(0xFF0000)
        let reversed = palette.cellColors(fg: red, bg: 0, mods: CellModifiers.reversed.rawValue)
        #expect(reversed.fg == palette.background)
        #expect(reversed.bg == RGB(255, 0, 0))
        let hidden = palette.cellColors(fg: red, bg: 0, mods: CellModifiers.hidden.rawValue)
        #expect(hidden.fg == hidden.bg)
    }
}

@Suite("Session locator")
struct SessionLocatorTests {
    @Test func homeSelection() {
        #expect(SessionLocator.resolveHome(override: "/x", environment: ["LUVUS_HOME": "/y"], userHome: "/u") == "/x")
        #expect(SessionLocator.resolveHome(override: "  ", environment: ["LUVUS_HOME": "/y"], userHome: "/u") == "/y")
        #expect(SessionLocator.resolveHome(override: nil, environment: [:], userHome: "/u") == "/u/.luvus")
    }

    @Test func defaultAndNamedSockets() {
        let locator = SessionLocator(home: "/Users/a/.luvus", userID: 501)
        #expect(locator.clientSocketPath(session: nil) == "/Users/a/.luvus/luvus-client.sock")
        #expect(locator.apiSocketPath(session: nil) == "/Users/a/.luvus/luvus.sock")
        #expect(locator.clientSocketPath(session: "work") == "/Users/a/.luvus/sessions/work/luvus-client.sock")
    }

    @Test func longPathsUseOwnerScopedAlias() {
        let home = "/Users/a/" + String(repeating: "x", count: 90)
        let locator = SessionLocator(home: home, userID: 501)
        let logical = home + "/luvus-client.sock"
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in logical.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100_0000_01B3
        }
        let expected = String(format: "/private/tmp/luvus-501/%016llx-client.sock", hash)
        #expect(locator.clientSocketPath(session: nil) == expected)
        #expect(locator.apiSocketPath(session: nil).hasSuffix("-api.sock"))
    }

    @Test func sessionNames() throws {
        #expect(try SessionLocator.normalize(sessionName: "default") == nil)
        #expect(try SessionLocator.normalize(sessionName: "work.2_a-b") == "work.2_a-b")
        for bad in ["", "a/b", "../x", "雪", String(repeating: "a", count: 65)] {
            #expect(throws: SessionLocator.LocatorError.self) { try SessionLocator.normalize(sessionName: bad) }
        }
    }
}

@Suite("Server launcher")
struct ServerLauncherTests {
    @Test func configuredPathWinsOrFails() {
        #expect(ServerLauncher.locateBinary(configured: "/custom/luvus", environment: [:]) { $0 == "/custom/luvus" }
            == "/custom/luvus")
        #expect(ServerLauncher.locateBinary(configured: "/missing/luvus", environment: [:]) { $0 == "/opt/homebrew/bin/luvus" }
            == nil)
    }

    @Test func searchesPathThenKnownLocations() {
        let env = ["PATH": "/a:/b"]
        #expect(ServerLauncher.locateBinary(configured: nil, environment: env) { $0 == "/b/luvus" } == "/b/luvus")
        #expect(ServerLauncher.locateBinary(configured: nil, environment: env) { $0 == "/opt/homebrew/bin/luvus" }
            == "/opt/homebrew/bin/luvus")
        #expect(ServerLauncher.locateBinary(configured: nil, environment: env) { _ in false } == nil)
    }

    @Test func childEnvironmentDropsSelectors() {
        let env = ServerLauncher.childEnvironment(
            base: ["LUVUS_SOCKET_PATH": "/s", "LUVUS_SESSION": "x", "PATH": "/bin"], home: "/h"
        )
        #expect(env == ["PATH": "/bin", "LUVUS_HOME": "/h"])
        #expect(ServerLauncher.childEnvironment(base: ["LUVUS_HOME": "/keep"], home: nil) == ["LUVUS_HOME": "/keep"])
    }

    @Test func arguments() {
        #expect(ServerLauncher.arguments(session: nil) == ["server", "start"])
        #expect(ServerLauncher.arguments(session: "w") == ["--session", "w", "server", "start"])
    }
}

@Suite("Key translation")
struct KeyTranslatorTests {
    typealias K = KeyTranslator.VirtualKey

    func translate(_ code: UInt16, _ chars: String?, _ mods: HostModifiers = [], repeat isRepeat: Bool = false) -> KeyEvent? {
        KeyTranslator.translate(keyCode: code, charactersIgnoringModifiers: chars, modifiers: mods, isRepeat: isRepeat)
    }

    @Test func namedKeys() {
        #expect(translate(K.returnKey, "\r") == KeyEvent(.enter))
        #expect(translate(K.returnKey, "\r", .shift) == KeyEvent(.enter, modifiers: .shift))
        #expect(translate(K.keypadEnter, "\u{3}") == KeyEvent(.enter))
        #expect(translate(K.tab, "\t") == KeyEvent(.tab))
        #expect(translate(K.tab, "\u{19}", .shift) == KeyEvent(.backTab, modifiers: .shift))
        #expect(translate(K.delete, "\u{7f}") == KeyEvent(.backspace))
        #expect(translate(K.delete, "\u{7f}", .option) == KeyEvent(.backspace, modifiers: .alt))
        #expect(translate(K.forwardDelete, "\u{F728}") == KeyEvent(.delete))
        #expect(translate(K.escape, "\u{1b}") == KeyEvent(.esc))
        #expect(translate(K.leftArrow, "\u{F702}", [.control, .option]) == KeyEvent(.left, modifiers: [.control, .alt]))
        #expect(translate(K.pageDown, "\u{F72D}") == KeyEvent(.pageDown))
        #expect(translate(96, "\u{F708}") == KeyEvent(.function(5)))
        #expect(translate(90, "\u{F717}", .shift) == KeyEvent(.function(20), modifiers: .shift))
    }

    @Test func characterChords() {
        #expect(translate(11, "b", .control) == KeyEvent(.char("b"), modifiers: .control))
        #expect(translate(0, "A", [.control, .shift]) == KeyEvent(.char("A"), modifiers: [.control, .shift]))
        #expect(translate(0, "a", .option) == KeyEvent(.char("a"), modifiers: .alt))
        #expect(translate(8, "c", .command) == KeyEvent(.char("c"), modifiers: .superKey))
        #expect(translate(49, " ", .control) == KeyEvent(.char(" "), modifiers: .control))
        #expect(translate(0, "a", .control, repeat: true) == KeyEvent(.char("a"), modifiers: .control, kind: .repeat))
    }

    @Test func capsLockLettersReportLikeCrossterm() {
        #expect(translate(0, "A") == KeyEvent(.char("A"), modifiers: .shift))
        #expect(translate(0, "A", .control) == KeyEvent(.char("a"), modifiers: .control))
    }

    @Test func unknownKeysAreDropped() {
        #expect(translate(200, nil) == nil)
        #expect(translate(200, "\u{F739}") == nil)
        #expect(translate(200, "ab") == nil)
    }

    @Test func textInputBypass() {
        #expect(!KeyTranslator.bypassesTextInput(keyCode: 0, modifiers: []))
        #expect(!KeyTranslator.bypassesTextInput(keyCode: 0, modifiers: .shift))
        #expect(KeyTranslator.bypassesTextInput(keyCode: 0, modifiers: .option))
        #expect(KeyTranslator.bypassesTextInput(keyCode: 0, modifiers: .control))
        #expect(KeyTranslator.bypassesTextInput(keyCode: K.returnKey, modifiers: []))
        #expect(KeyTranslator.bypassesTextInput(keyCode: 122, modifiers: []))
    }

    @Test func committedText() {
        #expect(KeyTranslator.textEvents("aB雪\n") == [
            KeyEvent(.char("a")),
            KeyEvent(.char("B"), modifiers: .shift),
            KeyEvent(.char("雪")),
            KeyEvent(.enter),
        ])
    }
}
