import AppKit
import ShalatCore

/// Central design tokens: SF Pro Rounded typography, monospaced digits,
/// prayer-specific colors (always paired with SF Symbols + text), and readable glass tints.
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

    /// Prayer accent colors (soft, high-contrast in both Light & Dark appearances).
    static func prayerColor(for kind: PrayerKind) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            switch kind {
            case .imsak:
                return isDark
                    ? NSColor(srgbRed: 0.56, green: 0.72, blue: 0.98, alpha: 1)
                    : NSColor(srgbRed: 0.22, green: 0.38, blue: 0.74, alpha: 1)
            case .fajr:
                return isDark
                    ? NSColor(srgbRed: 0.75, green: 0.67, blue: 0.98, alpha: 1)
                    : NSColor(srgbRed: 0.42, green: 0.31, blue: 0.72, alpha: 1)
            case .sunrise:
                return isDark
                    ? NSColor(srgbRed: 0.99, green: 0.76, blue: 0.58, alpha: 1)
                    : NSColor(srgbRed: 0.78, green: 0.43, blue: 0.16, alpha: 1)
            case .dhuha:
                return isDark
                    ? NSColor(srgbRed: 0.99, green: 0.87, blue: 0.45, alpha: 1)
                    : NSColor(srgbRed: 0.70, green: 0.53, blue: 0.04, alpha: 1)
            case .dhuhr:
                return isDark
                    ? NSColor(srgbRed: 0.99, green: 0.80, blue: 0.32, alpha: 1)
                    : NSColor(srgbRed: 0.74, green: 0.49, blue: 0.02, alpha: 1)
            case .asr:
                return isDark
                    ? NSColor(srgbRed: 0.99, green: 0.65, blue: 0.36, alpha: 1)
                    : NSColor(srgbRed: 0.78, green: 0.37, blue: 0.06, alpha: 1)
            case .maghrib:
                return isDark
                    ? NSColor(srgbRed: 0.98, green: 0.52, blue: 0.47, alpha: 1)
                    : NSColor(srgbRed: 0.78, green: 0.22, blue: 0.20, alpha: 1)
            case .isha:
                return isDark
                    ? NSColor(srgbRed: 0.60, green: 0.72, blue: 0.99, alpha: 1)
                    : NSColor(srgbRed: 0.24, green: 0.33, blue: 0.72, alpha: 1)
            }
        }
    }

    /// Ring / button colors for Focus vs calm green Rest.
    static func phaseColor(for phase: FocusPhase) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            switch phase {
            case .focus:
                return isDark
                    ? NSColor(srgbRed: 0.98, green: 0.64, blue: 0.34, alpha: 1)
                    : NSColor(srgbRed: 0.82, green: 0.38, blue: 0.08, alpha: 1)
            case .shortRest, .longRest:
                return isDark
                    ? NSColor(srgbRed: 0.40, green: 0.85, blue: 0.60, alpha: 1)
                    : NSColor(srgbRed: 0.12, green: 0.56, blue: 0.32, alpha: 1)
            }
        }
    }

    /// Readable tint layered over NSVisualEffectView so WCAG AA contrast holds on any wallpaper.
    static func backdropTint(solid: Bool) -> NSColor {
        let reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        let useSolid = solid || reduceTransparency
        return NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            if useSolid {
                return isDark
                    ? NSColor(srgbRed: 0.11, green: 0.12, blue: 0.14, alpha: 1.0)
                    : NSColor(srgbRed: 0.97, green: 0.97, blue: 0.98, alpha: 1.0)
            } else {
                return isDark
                    ? NSColor(srgbRed: 0.08, green: 0.09, blue: 0.11, alpha: 0.58)
                    : NSColor(srgbRed: 0.98, green: 0.98, blue: 0.99, alpha: 0.72)
            }
        }
    }

    static var borderStroke: NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return isDark
                ? NSColor.white.withAlphaComponent(0.16)
                : NSColor.black.withAlphaComponent(0.12)
        }
    }

    static var dividerColor: NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return isDark
                ? NSColor.white.withAlphaComponent(0.14)
                : NSColor.black.withAlphaComponent(0.10)
        }
    }

    static var subtleSurface: NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return isDark
                ? NSColor.white.withAlphaComponent(0.08)
                : NSColor.black.withAlphaComponent(0.05)
        }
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
