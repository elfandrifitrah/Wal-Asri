import Foundation
import ShalatCore

/// Resolves localized strings from Bundle.main (.app bundle) or SPM Bundle.module.
enum L10n {
    private static let resourceBundle: Bundle = {
        // When running inside a packaged .app bundle, Localizable.strings lives in Bundle.main.
        if Bundle.main.path(forResource: "Localizable", ofType: "strings") != nil {
            return .main
        }
        #if SWIFT_PACKAGE
        return .module
        #else
        return .main
        #endif
    }()

    static func tr(_ key: String) -> String {
        NSLocalizedString(key, tableName: "Localizable", bundle: resourceBundle, value: key, comment: "")
    }

    static func tr(_ key: String, _ args: CVarArg...) -> String {
        let format = tr(key)
        return String(format: format, locale: Locale.current, arguments: args)
    }

    static func prayerName(_ kind: PrayerKind, isJumuah: Bool = false) -> String {
        if kind == .dhuhr && isJumuah {
            return tr("prayer.jumuah")
        }
        return tr("prayer.\(kind.rawValue)")
    }

    static func formatClock(_ date: Date, timeZone: TimeZone, preference: TimeFormatPreference) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = timeZone
        formatter.locale = Locale.current
        switch preference {
        case .system:
            formatter.timeStyle = .short
            formatter.dateStyle = .none
        case .hour24:
            formatter.locale = Locale(identifier: "en_GB")
            formatter.dateFormat = "HH:mm"
        case .hour12:
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "h:mm a"
        }
        return formatter.string(from: date)
    }

    static func formatDurationMMSS(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(ceil(seconds)))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    static func formatRelativeMinutes(_ seconds: TimeInterval) -> String {
        let mins = Int(ceil(seconds / 60.0))
        if mins <= 0 { return tr("pill.in_less_than_min") }
        if mins < 60 { return tr("pill.in_minutes", mins) }
        return tr("pill.in_hours_minutes", mins / 60, mins % 60)
    }

    static func chimeURL() -> URL? {
        if let url = Bundle.main.url(forResource: "chime", withExtension: "caf") {
            return url
        }
        #if SWIFT_PACKAGE
        return Bundle.module.url(forResource: "chime", withExtension: "caf")
        #else
        return nil
        #endif
    }
}
