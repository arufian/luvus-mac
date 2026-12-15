// Renders docs/screenshot.png: an illustrative window of the app attached to
// a Luvus session. All projects, agents and output are made up.
//   swift scripts/make-screenshot.swift docs/screenshot.png
import AppKit

let output = CommandLine.arguments.dropFirst().first ?? "docs/screenshot.png"
let cols = 168, rows = 50
let scale: CGFloat = 2
let font = CTFontCreateWithName("Menlo" as CFString, 12, nil)
let boldFont = CTFontCreateCopyWithSymbolicTraits(font, 0, nil, .traitBold, .traitBold) ?? font
var glyph = CTFontGetGlyphWithName(font, "M" as CFString)
var advance = CGSize.zero
CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, &advance, 1)
let cellW = advance.width, cellH: CGFloat = 15

// MARK: Palette

let bg: UInt32 = 0x0b0d10, sidebarBg: UInt32 = 0x111318, selBg: UInt32 = 0x1c2129
let fg: UInt32 = 0xd4d4d4, dim: UInt32 = 0x6b7280, faint: UInt32 = 0x434a56
let lime: UInt32 = 0xc6ff1a, green: UInt32 = 0x7fd6a4, yellow: UInt32 = 0xf2c14e
let red: UInt32 = 0xff6b6b, blue: UInt32 = 0x6cb6ff, border: UInt32 = 0x2a2f38, black: UInt32 = 0x0b0d10

func color(_ hex: UInt32) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: 1)
}

// MARK: Cell grid

struct Cell { var ch: Character = " "; var fg: UInt32 = 0xd4d4d4; var bg: UInt32 = 0x0b0d10; var bold = false }
var grid = Array(repeating: Array(repeating: Cell(), count: cols), count: rows)

func fill(_ r: Int, _ c0: Int, _ c1: Int, _ b: UInt32) {
    for c in c0..<c1 { grid[r][c].bg = b }
}
func put(_ r: Int, _ c: Int, _ text: String, _ f: UInt32 = fg, bg b: UInt32? = nil, bold: Bool = false) {
    var col = c
    for ch in text where col < cols {
        grid[r][col].ch = ch; grid[r][col].fg = f; grid[r][col].bold = bold
        if let b { grid[r][col].bg = b }
        col += 1
    }
}
func hline(_ r: Int, _ c0: Int, _ c1: Int, _ f: UInt32 = border) {
    for c in c0..<c1 { grid[r][c].ch = "─"; grid[r][c].fg = f }
}
func vline(_ c: Int, _ r0: Int, _ r1: Int, _ f: UInt32 = border) {
    for r in r0..<r1 { grid[r][c].ch = "│"; grid[r][c].fg = f }
}

// MARK: Layout

let side = 26                 // sidebar width
let mid = 104                 // split between left and right panes
let split = 31                // split between top-left and bottom-left panes
let last = rows - 1           // status bar row

for r in 0..<last { fill(r, 0, side, sidebarBg) }

// Tab bar and sidebar header.
put(0, 1, "❯ luvus", lime, bold: true); put(0, 9, "v0.14", faint); put(0, 18, " Menu ", black, bg: yellow, bold: true)
put(0, side + 1, " 1 ", black, bg: lime, bold: true); put(0, side + 4, " ×", dim)
put(0, side + 8, "⎇ git", dim); put(0, side + 15, "+", lime, bold: true)

// Workspaces.
put(2, 1, "WORKSPACES", dim, bold: true); put(2, side - 2, "+", lime)
let workspaces: [(String, String, String, Bool)] = [
    ("weather-api", "main", "~/src/weather-api", false),
    ("luvus-mac", "main", "~/src/luvus-mac", true),
    ("dotfiles", "", "~/dotfiles", false),
]
var row = 3
for (name, branch, path, active) in workspaces {
    if active { fill(row, 0, side, selBg); fill(row + 1, 0, side, selBg) }
    put(row, 1, active ? "●" : "○", active ? green : dim)
    put(row, 3, name, active ? lime : fg, bold: true)
    if !branch.isEmpty { put(row, 4 + name.count, branch, faint) }
    put(row + 1, 3, path, faint)
    row += 2
}

// Agents.
let agentsTop = 22
put(agentsTop, 1, "AGENTS", dim, bold: true)
put(agentsTop, 9, " All ", black, bg: lime, bold: true); put(agentsTop, 15, "Active", dim)
let agents: [(String, UInt32, String, String)] = [
    ("working", yellow, "claude", "luvus-mac · tab 1"),
    ("blocked", red, "codex", "weather-api · tab 1"),
    ("done", green, "claude", "weather-api · tab 2"),
    ("idle", dim, "opencode", "dotfiles · tab 1"),
    ("resume", faint, "claude", "luvus-mac"),
    ("resume", faint, "codex", "weather-api"),
]
row = agentsTop + 2
for (state, dot, agent, place) in agents {
    put(row, 1, state == "resume" ? "○" : "●", dot)
    put(row, 3, state, state == "resume" ? faint : dot)
    put(row, 11, agent, fg, bold: true)
    put(row + 1, 3, place, faint)
    row += 2
}

// Pane frames.
func paneTitle(_ r: Int, _ c0: Int, _ c1: Int, _ title: String, focused: Bool) {
    hline(r, c0, c1, focused ? lime : border)
    put(r, c0 + 1, " ● ", focused ? green : dim)
    put(r, c0 + 4, title + " ", focused ? fg : dim, bold: focused)
    if focused { put(r, c1 - 3, " × ", lime) }
}
vline(mid, 1, last)
paneTitle(1, side, mid, "~/src/luvus-mac", focused: true)
paneTitle(split, side, mid, "~/src/luvus-mac", focused: false)
paneTitle(1, mid + 1, cols, "~/src/weather-api", focused: false)

// Top-left pane: an agent at work.
var r = 3
let L = side + 2
func agentLine(_ text: String, _ f: UInt32 = fg, bold: Bool = false, at c: Int = L) { put(r, c, text, f, bold: bold); r += 1 }
put(r, L, "›", lime, bold: true); put(r, L + 2, "Add a Settings window for the font family and size", fg, bold: true); r += 2
put(r, L, "●", green); agentLine("I'll add a Settings scene with a font picker and a size stepper.", at: L + 2); r += 1
put(r, L, "●", blue); agentLine("Read Sources/LuvusApp/AppSettings.swift", dim, at: L + 2)
put(r, L, "●", blue); agentLine("Edit Sources/LuvusApp/Views.swift", dim, at: L + 2)
for line in [
    "+ Section(\"Font\") {",
    "+     Picker(\"Family\", selection: $settings.fontFamily) { familyRows }",
    "+     Stepper(\"Size\", value: $settings.fontSize, in: 9...28)",
    "+ }",
] { agentLine(line, green, at: L + 4) }
put(r, L, "●", blue); agentLine("Bash scripts/test.sh", dim, at: L + 2)
agentLine("✔ Test run with 39 tests in 8 suites passed after 0.010 seconds.", green, at: L + 4)
r += 1
put(r, L, "●", green); agentLine("Done. Changing the font now re-measures the cell grid and sends", at: L + 2)
agentLine("a resize to the server, so every pane reflows at once.", at: L + 2)
r += 1
put(r, L, "✻", yellow); agentLine("Reviewing the diff… (12s · esc to interrupt)", yellow, at: L + 2)
hline(26, L, mid - 2, faint); put(27, L, "›", lime, bold: true); put(27, L + 2, "█", fg); hline(28, L, mid - 2, faint)
put(29, L, "41% context · $0.42 session · $3.10 today", faint)

// Bottom-left pane: a shell.
r = split + 2
func prompt(_ cmd: String) {
    put(r, L, "~/src/luvus-mac", blue, bold: true); put(r, L + 16, "main", green); put(r, L + 21, "❯", lime, bold: true)
    put(r, L + 23, cmd, fg); r += 1
}
prompt("swift build")
agentLine("Building for debugging...", dim)
agentLine("[41/41] Linking LuvusMacClient", dim)
agentLine("Build complete! (6.84s)", green)
prompt("git log --oneline -3")
put(r, L, "4c1e9a2", yellow); agentLine("feat(settings): add font family and size", at: L + 8)
put(r, L, "9b07d3f", yellow); agentLine("fix(input): keep Option as Alt for dead keys", at: L + 8)
put(r, L, "81bad98", yellow); agentLine("feat: initial release of the unofficial Luvus Mac Client", at: L + 8)
prompt("")
put(r - 1, L + 23, "█", fg)

// Right pane: a second agent waiting for approval.
r = 3
let R = mid + 3
put(r, R, "›", lime, bold: true); put(r, R + 2, "Add retry with backoff to the forecast client", fg, bold: true); r += 2
put(r, R, "•", green); put(r, R + 2, "Explored src/client.rs, src/forecast.rs", dim); r += 1
put(r, R, "•", green); put(r, R + 2, "Updated src/client.rs (+38 -6)", dim); r += 2
for line in [
    "  let mut delay = Duration::from_millis(200);",
    "  for attempt in 1..=MAX_ATTEMPTS {",
    "      match self.fetch(&url).await {",
    "          Ok(body) => return Ok(body),",
    "          Err(e) if e.is_retryable() => {",
    "              sleep(delay).await;",
    "              delay = (delay * 2).min(MAX_DELAY);",
    "          }",
    "          Err(e) => return Err(e),",
    "      }",
    "  }",
] { put(r, R, line, line.contains("Err(e) =>") ? fg : blue); r += 1 }
r += 1
let boxTop = r
let boxRight = cols - 3
hline(boxTop, R, boxRight, yellow); hline(boxTop + 9, R, boxRight, yellow)
vline(R, boxTop + 1, boxTop + 9, yellow); vline(boxRight, boxTop + 1, boxTop + 9, yellow)
put(boxTop, R, "┌", yellow); put(boxTop, boxRight, "┐", yellow)
put(boxTop + 9, R, "└", yellow); put(boxTop + 9, boxRight, "┘", yellow)
put(boxTop + 1, R + 2, "Allow this command?", yellow, bold: true)
put(boxTop + 3, R + 2, "$ cargo test forecast", fg, bold: true)
put(boxTop + 5, R + 2, "▸ 1. Yes, run it", lime, bold: true)
put(boxTop + 6, R + 4, "2. Yes, and don't ask again for cargo test", fg)
put(boxTop + 7, R + 4, "3. No, tell the agent what to do instead", fg)
put(last - 2, R, "weather-api", blue, bold: true); put(last - 2, R + 12, "main +38 -6", faint)
put(last - 2, cols - 22, "approval needed", red)

// Status bar.
fill(last, 0, cols, sidebarBg)
put(last, 1, " ^Space ", black, bg: lime, bold: true); put(last, 10, "prefix", dim)
put(last, 19, " ^Space ? ", black, bg: lime, bold: true); put(last, 30, "all shortcuts", dim)
let right = "NORMAL · 3 panes · tab 1/2 · luvus-mac"
put(last, cols - right.count - 1, right, dim)

// MARK: Draw

let titleH: CGFloat = 28, pad: CGFloat = 48
let contentW = CGFloat(cols) * cellW + 12, contentH = CGFloat(rows) * cellH + 12
let winW = contentW, winH = contentH + titleH
let W = Int((winW + pad * 2) * scale), H = Int((winH + pad * 2) * scale)
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.scaleBy(x: scale, y: scale)
// Flip so y grows downward, like the terminal grid.
ctx.translateBy(x: 0, y: winH + pad * 2); ctx.scaleBy(x: 1, y: -1)

// Backdrop.
ctx.drawLinearGradient(
    CGGradient(colorsSpace: space, colors: [color(0x3a4256), color(0x1b1f2a)] as CFArray, locations: [0, 1])!,
    start: .zero, end: CGPoint(x: winW + pad * 2, y: winH + pad * 2), options: [])

// Window with shadow.
let win = CGRect(x: pad, y: pad, width: winW, height: winH)
let winPath = CGPath(roundedRect: win, cornerWidth: 10, cornerHeight: 10, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 14), blur: 40, color: CGColor(gray: 0, alpha: 0.55))
ctx.addPath(winPath); ctx.setFillColor(color(bg)); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState(); ctx.addPath(winPath); ctx.clip()

// Title bar.
ctx.setFillColor(color(0x24272e)); ctx.fill(CGRect(x: pad, y: pad, width: winW, height: titleH))
ctx.setFillColor(color(0x000000)); ctx.fill(CGRect(x: pad, y: pad + titleH - 1, width: winW, height: 1))
for (i, c) in [UInt32(0xff5f57), 0xfebc2e, 0x28c840].enumerated() {
    ctx.setFillColor(color(c))
    ctx.fillEllipse(in: CGRect(x: pad + 14 + CGFloat(i) * 20, y: pad + 8, width: 12, height: 12))
}

func drawText(_ text: String, font: CTFont, color c: UInt32, x: CGFloat, baseline: CGFloat) {
    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color(c)]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
    ctx.saveGState()
    ctx.textMatrix = .identity
    ctx.translateBy(x: x, y: baseline); ctx.scaleBy(x: 1, y: -1)
    ctx.textPosition = .zero
    CTLineDraw(line, ctx)
    ctx.restoreGState()
}

let title = "Luvus Mac Client · default"
let titleFont = CTFontCreateUIFontForLanguage(.emphasizedSystem, 13, nil)!
let titleLine = CTLineCreateWithAttributedString(NSAttributedString(string: title, attributes: [.font: titleFont]))
let titleWidth = CTLineGetTypographicBounds(titleLine, nil, nil, nil)
drawText(title, font: titleFont, color: 0xc9ccd3, x: pad + (winW - titleWidth) / 2, baseline: pad + 18)

// Cells.
let ox = pad + 6, oy = pad + titleH + 6
let ascent = CTFontGetAscent(font)
for (ri, line) in grid.enumerated() {
    for (ci, cell) in line.enumerated() {
        let x = ox + CGFloat(ci) * cellW, y = oy + CGFloat(ri) * cellH
        if cell.bg != bg {
            ctx.setFillColor(color(cell.bg)); ctx.fill(CGRect(x: x, y: y, width: cellW + 0.5, height: cellH))
        }
        if cell.ch == "█" {
            ctx.setFillColor(color(cell.fg)); ctx.fill(CGRect(x: x, y: y + 1, width: cellW, height: cellH - 2))
        } else if cell.ch == "─" {
            ctx.setFillColor(color(cell.fg)); ctx.fill(CGRect(x: x, y: y + cellH / 2, width: cellW + 0.5, height: 1))
        } else if cell.ch == "│" {
            ctx.setFillColor(color(cell.fg)); ctx.fill(CGRect(x: x + cellW / 2, y: y, width: 1, height: cellH + 0.5))
        } else if "┌┐└┘".contains(cell.ch) {
            let cx = x + cellW / 2, cy = y + cellH / 2
            ctx.setFillColor(color(cell.fg))
            let right = cell.ch == "┌" || cell.ch == "└", down = cell.ch == "┌" || cell.ch == "┐"
            ctx.fill(right ? CGRect(x: cx, y: cy, width: cellW / 2 + 0.5, height: 1) : CGRect(x: x, y: cy, width: cellW / 2 + 1, height: 1))
            ctx.fill(down ? CGRect(x: cx, y: cy, width: 1, height: cellH / 2 + 0.5) : CGRect(x: cx, y: y, width: 1, height: cellH / 2 + 1))
        } else if cell.ch != " " {
            drawText(String(cell.ch), font: cell.bold ? boldFont : font, color: cell.fg,
                     x: x, baseline: y + ascent + (cellH - CTFontGetAscent(font) - CTFontGetDescent(font)) / 2)
        }
    }
}
ctx.restoreGState()

let image = ctx.makeImage()!
let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
try data.write(to: URL(fileURLWithPath: output))
print("Wrote \(output) (\(W)×\(H))")
