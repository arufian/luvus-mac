import AppKit
import Observation

/// User preferences, persisted in UserDefaults.
@MainActor
@Observable
final class AppSettings {
    static let defaultFontSize: Double = 13
    static let fontSizeRange: ClosedRange<Double> = 8...36

    @ObservationIgnored private let defaults: UserDefaults

    /// Empty means the system monospaced font (SF Mono).
    var fontFamily: String { didSet { defaults.set(fontFamily, forKey: Keys.fontFamily) } }
    var fontSize: Double { didSet { defaults.set(fontSize, forKey: Keys.fontSize) } }
    /// Empty means search PATH and the usual install locations.
    var binaryPath: String { didSet { defaults.set(binaryPath, forKey: Keys.binaryPath) } }
    /// Empty means `$LUVUS_HOME`, else `~/.luvus`.
    var homeOverride: String { didSet { defaults.set(homeOverride, forKey: Keys.homeOverride) } }

    private enum Keys {
        static let fontFamily = "fontFamily"
        static let fontSize = "fontSize"
        static let binaryPath = "binaryPath"
        static let homeOverride = "homeOverride"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        fontFamily = defaults.string(forKey: Keys.fontFamily) ?? ""
        let size = defaults.double(forKey: Keys.fontSize)
        fontSize = size > 0 ? min(max(size, Self.fontSizeRange.lowerBound), Self.fontSizeRange.upperBound) : Self.defaultFontSize
        binaryPath = defaults.string(forKey: Keys.binaryPath) ?? ""
        homeOverride = defaults.string(forKey: Keys.homeOverride) ?? ""
    }

    var resolvedFont: NSFont {
        let size = CGFloat(fontSize)
        if !fontFamily.isEmpty,
           let font = NSFontManager.shared.font(withFamily: fontFamily, traits: [], weight: 5, size: size) {
            return font
        }
        return NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
    }

    func adjustFontSize(by delta: Double) {
        fontSize = min(max(fontSize + delta, Self.fontSizeRange.lowerBound), Self.fontSizeRange.upperBound)
    }

    /// Installed fixed-pitch font families, for the Settings picker.
    static let monospacedFamilies: [String] = {
        let manager = NSFontManager.shared
        return manager.availableFontFamilies.filter { family in
            guard let font = manager.font(withFamily: family, traits: [], weight: 5, size: 13) else { return false }
            return font.isFixedPitch || manager.traits(of: font).contains(.fixedPitchFontMask)
        }.sorted()
    }()
}
