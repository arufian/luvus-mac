import Foundation

/// The client-side copy of the server-rendered screen. Full frames replace it;
/// diffs patch changed cells. Each apply reports which rows need redrawing.
public struct TerminalGrid: Sendable {
    public private(set) var width: Int = 0
    public private(set) var height: Int = 0
    public private(set) var cells: [CellData] = []
    public private(set) var hyperlinks: [FrameHyperlink] = []
    public private(set) var cursor: CursorPosition?
    public private(set) var cursorVisible = false
    public private(set) var cursorStyle = CursorStyle()

    public init() {}

    public init(frame: FrameData) {
        _ = apply(frame)
    }

    public func cell(column: Int, row: Int) -> CellData? {
        guard column >= 0, row >= 0, column < width, row < height else { return nil }
        return cells[row * width + column]
    }

    /// Text of one row, joining symbols (continuation cells are empty).
    public func rowText(_ row: Int) -> String {
        guard row >= 0, row < height else { return "" }
        return cells[(row * width)..<((row + 1) * width)].map(\.symbol).joined()
    }

    public var text: String {
        (0..<height).map(rowText).joined(separator: "\n")
    }

    /// Dirty rows produced by an apply.
    public enum Dirty: Equatable, Sendable {
        case all
        case rows(IndexSet)

        public var isEmpty: Bool {
            if case .rows(let rows) = self { return rows.isEmpty }
            return false
        }
    }

    @discardableResult
    public mutating func apply(_ frame: FrameData) -> Dirty {
        let expected = Int(frame.width) * Int(frame.height)
        width = Int(frame.width)
        height = Int(frame.height)
        if frame.cells.count == expected {
            cells = frame.cells
        } else {
            // Defensive: never index out of bounds on a malformed frame.
            cells = Array(frame.cells.prefix(expected))
            cells.append(contentsOf: repeatElement(CellData(symbol: " "), count: expected - cells.count))
        }
        hyperlinks = frame.hyperlinks
        cursor = frame.cursor
        cursorVisible = frame.cursorVisible
        cursorStyle = frame.cursorStyle
        return .all
    }

    @discardableResult
    public mutating func apply(_ diff: FrameDiff) -> Dirty {
        var dirty = IndexSet()
        if Int(diff.width) != width || Int(diff.height) != height {
            // A diff for other dimensions cannot be placed; the server sends a
            // full frame after every resize, so wait for it.
            return .rows(dirty)
        }
        let total = cells.count
        for run in diff.runs {
            var index = Int(run.start)
            for symbol in run.symbols {
                guard index < total else { break }
                cells[index] = CellData(symbol: symbol, fg: run.fg, bg: run.bg, mods: run.mods)
                if width > 0 { dirty.insert(index / width) }
                index += 1
            }
        }
        if cursor != diff.cursor || cursorVisible != diff.cursorVisible || cursorStyle != diff.cursorStyle {
            if let row = cursor?.row { dirty.insert(Int(row)) }
            if let row = diff.cursor?.row { dirty.insert(Int(row)) }
        }
        cursor = diff.cursor
        cursorVisible = diff.cursorVisible
        cursorStyle = diff.cursorStyle
        return .rows(dirty)
    }
}
