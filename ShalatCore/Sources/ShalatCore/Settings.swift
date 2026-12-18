import Foundation

/// Floating pill visual size scale (S default, grows text/icons/ring/targets together).
public enum PillSize: String, Codable, CaseIterable, Sendable, Identifiable {
    case small
    case medium
    case large
    case extraLarge

    public var id: String { rawValue }

    public var fontSize: Double {
        switch self {
        case .small:      return 13
        case .medium:     return 15
        case .large:      return 18
        case .extraLarge: return 22
        }
    }

    public var scaleFactor: Double {
        fontSize / 13.0
    }
}

/// Floating window placement mode.
public enum WindowPinMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case alwaysOnTop
    case pinnedToDesktop
    case hiddenToMenuBar

    public var id: String { rawValue }
}

/// Reminder alert style (chime + glow, or silent visual glow only).
public enum AlertStyle: String, Codable, CaseIterable, Sendable, Identifiable {
    case chime
    case silentGlow

    public var id: String { rawValue }
}

/// Clock display preference.
public enum TimeFormatPreference: String, Codable, CaseIterable, Sendable, Identifiable {
    case system
    case hour24
    case hour12

    public var id: String { rawValue }
}

/// Per-prayer minute adjustments clamped strictly to -30...+30 minutes.
public struct PrayerMinuteOffsets: Codable, Equatable, Sendable {
    public var fajr: Int
    public var sunrise: Int
    public var dhuhr: Int
    public var asr: Int
    public var maghrib: Int
    public var isha: Int

    public init(
        fajr: Int = 0,
        sunrise: Int = 0,
        dhuhr: Int = 0,
        asr: Int = 0,
        maghrib: Int = 0,
        isha: Int = 0
    ) {
        self.fajr = Self.clamp(fajr)
        self.sunrise = Self.clamp(sunrise)
        self.dhuhr = Self.clamp(dhuhr)
        self.asr = Self.clamp(asr)
        self.maghrib = Self.clamp(maghrib)
        self.isha = Self.clamp(isha)
    }

    public func clamped() -> PrayerMinuteOffsets {
        PrayerMinuteOffsets(
            fajr: fajr,
            sunrise: sunrise,
            dhuhr: dhuhr,
            asr: asr,
            maghrib: maghrib,
            isha: isha
        )
    }

    public func offset(for kind: PrayerKind) -> Int {
        switch kind {
        case .fajr:    return fajr
        case .sunrise: return sunrise
        case .dhuhr:   return dhuhr
        case .asr:     return asr
        case .maghrib: return maghrib
        case .isha:    return isha
        case .imsak:   return fajr
        case .dhuha:   return sunrise
        }
    }

    private static func clamp(_ value: Int) -> Int {
        min(30, max(-30, value))
    }
}

/// Focus preset identifiers.
public enum FocusPreset: String, Codable, CaseIterable, Sendable, Identifiable {
    case classic25_5
    case deep50_10
    case custom

    public var id: String { rawValue }
}

/// Versioned, range-clamped persisted application settings.
public struct AppSettings: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var hasCompletedOnboarding: Bool

    // Location & Prayer Calculation
    public var location: SavedLocation
    public var calculationPreset: CalculationPreset
    public var asrSchool: AsrSchool
    public var highLatitudeRule: HighLatRule
    public var minuteOffsets: PrayerMinuteOffsets

    // Tracked Optional Times
    public var showImsak: Bool
    public var showSunrise: Bool
    public var showDhuha: Bool

    // Reminders & Alerts
    public var alertStyle: AlertStyle
    public var preReminderMinutes: Int
    public var jumuahPreReminderMinutes: Int
    public var muteUntil: Date?
    public var muteIndefinitely: Bool

    // Focus (Pomodoro)
    public var focusPreset: FocusPreset
    public var focusMinutes: Int
    public var shortRestMinutes: Int
    public var longRestMinutes: Int
    public var sessionsBeforeLongRest: Int
    public var smartShalatGuardEnabled: Bool

    // Appearance & Window
    public var pillSize: PillSize
    public var pinMode: WindowPinMode
    public var pillOpacity: Double
    public var solidBackground: Bool
    public var timeFormat: TimeFormatPreference
    public var launchAtLogin: Bool
    public var showDockIcon: Bool

    public init(
        schemaVersion: Int = AppSettings.currentSchemaVersion,
        hasCompletedOnboarding: Bool = false,
        location: SavedLocation = .jakarta,
        calculationPreset: CalculationPreset = .kemenagRI,
        asrSchool: AsrSchool = .shafii,
        highLatitudeRule: HighLatRule = .automatic,
        minuteOffsets: PrayerMinuteOffsets = PrayerMinuteOffsets(),
        showImsak: Bool = false,
        showSunrise: Bool = false,
        showDhuha: Bool = false,
        alertStyle: AlertStyle = .chime,
        preReminderMinutes: Int = 10,
        jumuahPreReminderMinutes: Int = 30,
        muteUntil: Date? = nil,
        muteIndefinitely: Bool = false,
        focusPreset: FocusPreset = .classic25_5,
        focusMinutes: Int = 25,
        shortRestMinutes: Int = 5,
        longRestMinutes: Int = 15,
        sessionsBeforeLongRest: Int = 4,
        smartShalatGuardEnabled: Bool = true,
        pillSize: PillSize = .small,
        pinMode: WindowPinMode = .alwaysOnTop,
        pillOpacity: Double = 0.92,
        solidBackground: Bool = false,
        timeFormat: TimeFormatPreference = .system,
        launchAtLogin: Bool = false,
        showDockIcon: Bool = true
    ) {
        self.schemaVersion = schemaVersion
        self.hasCompletedOnboarding = hasCompletedOnboarding
        self.location = location
        self.calculationPreset = calculationPreset
        self.asrSchool = asrSchool
        self.highLatitudeRule = highLatitudeRule
        self.minuteOffsets = minuteOffsets.clamped()
        self.showImsak = showImsak
        self.showSunrise = showSunrise
        self.showDhuha = showDhuha
        self.alertStyle = alertStyle
        self.preReminderMinutes = Self.clampPreReminder(preReminderMinutes)
        self.jumuahPreReminderMinutes = Self.clampJumuahPreReminder(jumuahPreReminderMinutes)
        self.muteUntil = muteUntil
        self.muteIndefinitely = muteIndefinitely
        self.focusPreset = focusPreset
        self.focusMinutes = min(180, max(1, focusMinutes))
        self.shortRestMinutes = min(60, max(1, shortRestMinutes))
        self.longRestMinutes = min(90, max(5, longRestMinutes))
        self.sessionsBeforeLongRest = min(10, max(1, sessionsBeforeLongRest))
        self.smartShalatGuardEnabled = smartShalatGuardEnabled
        self.pillSize = pillSize
        self.pinMode = pinMode
        self.pillOpacity = min(1.0, max(0.30, pillOpacity))
        self.solidBackground = solidBackground
        self.timeFormat = timeFormat
        self.launchAtLogin = launchAtLogin
        self.showDockIcon = showDockIcon
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AppSettings()
        self.init(
            schemaVersion: (try? c.decode(Int.self, forKey: .schemaVersion)) ?? Self.currentSchemaVersion,
            hasCompletedOnboarding: (try? c.decode(Bool.self, forKey: .hasCompletedOnboarding)) ?? defaults.hasCompletedOnboarding,
            location: (try? c.decode(SavedLocation.self, forKey: .location)) ?? defaults.location,
            calculationPreset: (try? c.decode(CalculationPreset.self, forKey: .calculationPreset)) ?? defaults.calculationPreset,
            asrSchool: (try? c.decode(AsrSchool.self, forKey: .asrSchool)) ?? defaults.asrSchool,
            highLatitudeRule: (try? c.decode(HighLatRule.self, forKey: .highLatitudeRule)) ?? defaults.highLatitudeRule,
            minuteOffsets: (try? c.decode(PrayerMinuteOffsets.self, forKey: .minuteOffsets)) ?? defaults.minuteOffsets,
            showImsak: (try? c.decode(Bool.self, forKey: .showImsak)) ?? defaults.showImsak,
            showSunrise: (try? c.decode(Bool.self, forKey: .showSunrise)) ?? defaults.showSunrise,
            showDhuha: (try? c.decode(Bool.self, forKey: .showDhuha)) ?? defaults.showDhuha,
            alertStyle: (try? c.decode(AlertStyle.self, forKey: .alertStyle)) ?? defaults.alertStyle,
            preReminderMinutes: (try? c.decode(Int.self, forKey: .preReminderMinutes)) ?? defaults.preReminderMinutes,
            jumuahPreReminderMinutes: (try? c.decode(Int.self, forKey: .jumuahPreReminderMinutes)) ?? defaults.jumuahPreReminderMinutes,
            muteUntil: try? c.decodeIfPresent(Date.self, forKey: .muteUntil),
            muteIndefinitely: (try? c.decode(Bool.self, forKey: .muteIndefinitely)) ?? defaults.muteIndefinitely,
            focusPreset: (try? c.decode(FocusPreset.self, forKey: .focusPreset)) ?? defaults.focusPreset,
            focusMinutes: (try? c.decode(Int.self, forKey: .focusMinutes)) ?? defaults.focusMinutes,
            shortRestMinutes: (try? c.decode(Int.self, forKey: .shortRestMinutes)) ?? defaults.shortRestMinutes,
            longRestMinutes: (try? c.decode(Int.self, forKey: .longRestMinutes)) ?? defaults.longRestMinutes,
            sessionsBeforeLongRest: (try? c.decode(Int.self, forKey: .sessionsBeforeLongRest)) ?? defaults.sessionsBeforeLongRest,
            smartShalatGuardEnabled: (try? c.decode(Bool.self, forKey: .smartShalatGuardEnabled)) ?? defaults.smartShalatGuardEnabled,
            pillSize: (try? c.decode(PillSize.self, forKey: .pillSize)) ?? defaults.pillSize,
            pinMode: (try? c.decode(WindowPinMode.self, forKey: .pinMode)) ?? defaults.pinMode,
            pillOpacity: (try? c.decode(Double.self, forKey: .pillOpacity)) ?? defaults.pillOpacity,
            solidBackground: (try? c.decode(Bool.self, forKey: .solidBackground)) ?? defaults.solidBackground,
            timeFormat: (try? c.decode(TimeFormatPreference.self, forKey: .timeFormat)) ?? defaults.timeFormat,
            launchAtLogin: (try? c.decode(Bool.self, forKey: .launchAtLogin)) ?? defaults.launchAtLogin,
            showDockIcon: (try? c.decode(Bool.self, forKey: .showDockIcon)) ?? defaults.showDockIcon
        )
    }

    /// Returns an instance with all numeric properties validated & clamped.
    public func validated() -> AppSettings {
        AppSettings(
            schemaVersion: Self.currentSchemaVersion,
            hasCompletedOnboarding: hasCompletedOnboarding,
            location: location,
            calculationPreset: calculationPreset,
            asrSchool: asrSchool,
            highLatitudeRule: highLatitudeRule,
            minuteOffsets: minuteOffsets.clamped(),
            showImsak: showImsak,
            showSunrise: showSunrise,
            showDhuha: showDhuha,
            alertStyle: alertStyle,
            preReminderMinutes: preReminderMinutes,
            jumuahPreReminderMinutes: jumuahPreReminderMinutes,
            muteUntil: muteUntil,
            muteIndefinitely: muteIndefinitely,
            focusPreset: focusPreset,
            focusMinutes: focusMinutes,
            shortRestMinutes: shortRestMinutes,
            longRestMinutes: longRestMinutes,
            sessionsBeforeLongRest: sessionsBeforeLongRest,
            smartShalatGuardEnabled: smartShalatGuardEnabled,
            pillSize: pillSize,
            pinMode: pinMode,
            pillOpacity: pillOpacity,
            solidBackground: solidBackground,
            timeFormat: timeFormat,
            launchAtLogin: launchAtLogin,
            showDockIcon: showDockIcon
        )
    }

    public func isMuted(at now: Date) -> Bool {
        if muteIndefinitely { return true }
        if let until = muteUntil {
            return until > now
        }
        return false
    }

    public mutating func applyFocusPreset(_ preset: FocusPreset) {
        focusPreset = preset
        switch preset {
        case .classic25_5:
            focusMinutes = 25
            shortRestMinutes = 5
            longRestMinutes = 15
        case .deep50_10:
            focusMinutes = 50
            shortRestMinutes = 10
            longRestMinutes = 20
        case .custom:
            break
        }
    }

    public func isTracked(_ kind: PrayerKind) -> Bool {
        switch kind {
        case .fajr, .dhuhr, .asr, .maghrib, .isha:
            return true
        case .imsak:
            return showImsak
        case .sunrise:
            return showSunrise
        case .dhuha:
            return showDhuha
        }
    }

    private static func clampPreReminder(_ minutes: Int) -> Int {
        min(60, max(0, minutes))
    }

    private static func clampJumuahPreReminder(_ minutes: Int) -> Int {
        min(90, max(0, minutes))
    }
}

/// Safe UserDefaults persistence for AppSettings and Focus snapshot.
public final class SettingsStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let settingsKey = "walasri.settings.v1"
    private let focusKey = "walasri.focus_state.v1"
    private let frameKey = "walasri.pill_origin.v1"

    public init(userDefaults: UserDefaults = .standard) {
        self.defaults = userDefaults
    }

    public func loadSettings() -> AppSettings {
        guard let data = defaults.data(forKey: settingsKey) else {
            return AppSettings()
        }
        do {
            let decoded = try JSONDecoder().decode(AppSettings.self, from: data)
            return decoded.validated()
        } catch {
            return AppSettings()
        }
    }

    public func saveSettings(_ settings: AppSettings) {
        let valid = settings.validated()
        if let data = try? JSONEncoder().encode(valid) {
            defaults.set(data, forKey: settingsKey)
        }
    }

    public func loadFocusSnapshot() -> FocusSnapshot? {
        guard let data = defaults.data(forKey: focusKey) else { return nil }
        return try? JSONDecoder().decode(FocusSnapshot.self, from: data)
    }

    public func saveFocusSnapshot(_ snapshot: FocusSnapshot) {
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: focusKey)
        }
    }

    public func loadPillOrigin() -> (x: Double, y: Double)? {
        guard let dict = defaults.dictionary(forKey: frameKey),
              let x = dict["x"] as? Double,
              let y = dict["y"] as? Double,
              x.isFinite, y.isFinite else {
            return nil
        }
        return (x, y)
    }

    public func savePillOrigin(x: Double, y: Double) {
        guard x.isFinite, y.isFinite else { return }
        defaults.set(["x": x, "y": y], forKey: frameKey)
    }
}
