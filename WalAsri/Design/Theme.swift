import AppKit
import ShalatCore

/// Central design tokens matching Waqtu's signature deep slate-navy dark-glass aesthetic.
enum Theme {
    /// SF Pro Rounded font with optional monospaced digits so numbers never jitter.
    static func roundedFont(size: CGFloat, weight: NSFont.Weight = .medium, monospacedDigits: Bool = false) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        var descriptor = base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor
        if monospacedDigits {
            let featureSettings: [[NSFontDescriptor.FeatureKey: Any]] = [[
                .typeIdentifier: kNumberSpacingType,
                .selectorIdentifier: kMonospacedNumbersSelector
            ]]
            descriptor = descriptor.addingAttributes([.featureSettings: featureSettings])
        }
        return NSFont(descriptor: descriptor, size: size) ?? base
    }

    // Core dark-glass text & surface palette (#131926, #F8FAFC, #94A3B8)
    static let primaryText = NSColor(srgbRed: 0.973, green: 0.980, blue: 0.988, alpha: 1.0)   // #F8FAFC
    static let secondaryText = NSColor(srgbRed: 0.580, green: 0.639, blue: 0.722, alpha: 1.0) // #94A3B8
    static let subtleText = NSColor(srgbRed: 0.796, green: 0.835, blue: 0.882, alpha: 1.0)    // #CBD5E1
    static let dangerText = NSColor(srgbRed: 0.973, green: 0.443, blue: 0.443, alpha: 1.0)    // #F87171

    /// Vibrant prayer accent colors (always paired with SF Symbols + text).
    static func prayerColor(for kind: PrayerKind) -> NSColor {
        switch kind {
        case .imsak:   return NSColor(srgbRed: 0.376, green: 0.647, blue: 0.980, alpha: 1) // #60A5FA
        case .fajr:    return NSColor(srgbRed: 0.655, green: 0.545, blue: 0.980, alpha: 1) // #A78BFA
        case .sunrise: return NSColor(srgbRed: 0.992, green: 0.729, blue: 0.455, alpha: 1) // #FDBA74
        case .dhuha:   return NSColor(srgbRed: 0.992, green: 0.878, blue: 0.278, alpha: 1) // #FDE047
        case .dhuhr:   return NSColor(srgbRed: 0.984, green: 0.749, blue: 0.141, alpha: 1) // #FBBF24
        case .asr:     return NSColor(srgbRed: 0.984, green: 0.573, blue: 0.235, alpha: 1) // #FB923C
        case .maghrib: return NSColor(srgbRed: 0.957, green: 0.247, blue: 0.369, alpha: 1) // #F43F5E
        case .isha:    return NSColor(srgbRed: 0.506, green: 0.549, blue: 0.973, alpha: 1) // #818CF8
        }
    }

    /// Ring & button accent colors for Focus (#FB923C) vs calm green Rest (#34D399).
    static func phaseColor(for phase: FocusPhase) -> NSColor {
        switch phase {
        case .focus:
            return NSColor(srgbRed: 0.984, green: 0.573, blue: 0.235, alpha: 1) // #FB923C
        case .shortRest, .longRest:
            return NSColor(srgbRed: 0.204, green: 0.827, blue: 0.600, alpha: 1) // #34D399
        }
    }

    /// Deep velvety slate-navy glass tint (#131926) ensuring crisp WCAG AA contrast on any wallpaper.
    static func backdropTint(solid: Bool) -> NSColor {
        let reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        let useSolid = solid || reduceTransparency
        return NSColor(
            srgbRed: 0.075,
            green: 0.098,
            blue: 0.149,
            alpha: useSolid ? 0.99 : 0.86
        )
    }

    static var borderStroke: NSColor {
        NSColor.white.withAlphaComponent(0.18)
    }

    static var dividerColor: NSColor {
        NSColor.white.withAlphaComponent(0.14)
    }

    static var subtleSurface: NSColor {
        NSColor.white.withAlphaComponent(0.10)
    }

    /// Renders a crisp SF Symbol with preferred point size & weight.
    static func symbolImage(
        _ name: String,
        pointSize: CGFloat,
        weight: NSFont.Weight = .semibold
    ) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
    }
}
