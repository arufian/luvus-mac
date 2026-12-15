import AppKit
import CoreText

/// Fallback for Nerd Font icons (Powerline, devicons) that shell prompts and
/// agent UIs draw in the Unicode private-use area. The system cascade has no
/// such glyphs, so a symbol the terminal font cannot draw is drawn with an
/// installed Nerd Font, or else with the symbols font bundled inside kitty.app
/// when present. Nothing is installed or registered system-wide.
@MainActor
enum SymbolFallback {
    static let kittySymbolsPath = "/Applications/kitty.app/Contents/Resources/kitty/fonts/SymbolsNerdFontMono-Regular.ttf"

    /// Descriptor of the fallback symbols font, if any is available.
    static let descriptor: CTFontDescriptor? = {
        let families = NSFontManager.shared.availableFontFamilies
            .filter { $0.localizedCaseInsensitiveContains("Nerd Font") }
            .sorted { rank($0) < rank($1) }
        if let family = families.first {
            return CTFontDescriptorCreateWithAttributes([kCTFontFamilyNameAttribute: family] as CFDictionary)
        }
        guard FileManager.default.fileExists(atPath: kittySymbolsPath),
              let descriptors = CTFontManagerCreateFontDescriptorsFromURL(URL(fileURLWithPath: kittySymbolsPath) as CFURL)
                as? [CTFontDescriptor]
        else { return nil }
        return descriptors.first
    }()

    static func font(size: CGFloat) -> NSFont? {
        guard let descriptor else { return nil }
        return CTFontCreateWithFontDescriptor(descriptor, size, nil) as NSFont
    }

    /// Whether `font` has glyphs for every UTF-16 unit of `symbol`.
    static func covers(_ font: NSFont, _ symbol: String) -> Bool {
        let units = Array(symbol.utf16)
        var glyphs = [CGGlyph](repeating: 0, count: units.count)
        return CTFontGetGlyphsForCharacters(font as CTFont, units, &glyphs, units.count)
    }

    /// Private-use and other symbol code points a terminal font rarely has.
    static func isSymbolCandidate(_ symbol: String) -> Bool {
        guard let scalar = symbol.unicodeScalars.first else { return false }
        switch scalar.value {
        case 0xE000...0xF8FF, 0xF0000...0xFFFFD, 0x100000...0x10FFFD: return true
        case 0x2500...0x27BF, 0x2B00...0x2BFF: return true
        default: return false
        }
    }

    private static func rank(_ family: String) -> Int {
        switch family {
        case "Symbols Nerd Font Mono": return 0
        case "Symbols Nerd Font": return 1
        default: return family.localizedCaseInsensitiveContains("Mono") ? 2 : 3
        }
    }
}
