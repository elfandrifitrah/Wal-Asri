import Adhan
import Foundation

/// A single prayer or Islamic reference time entry for a specific calendar day.
public struct PrayerEntry: Equatable, Sendable, Identifiable {
    public let kind: PrayerKind
    public let time: Date
    public let isJumuah: Bool

    public var id: String {
        "\(kind.rawValue)-\(Int(time.timeIntervalSince1970))"
    }

    public init(kind: PrayerKind, time: Date, isJumuah: Bool = false) {
        self.kind = kind
        self.time = time
        self.isJumuah = isJumuah
    }
}

/// Calculated daily schedule in the target location's own time zone.
public struct DayPrayerSchedule: Equatable, Sendable {
    public let dateComponents: DateComponents
    public let timeZone: TimeZone
    public let isFriday: Bool
    public let entries: [PrayerEntry]

    public init(dateComponents: DateComponents, timeZone: TimeZone, isFriday: Bool, entries: [PrayerEntry]) {
        self.dateComponents = dateComponents
        self.timeZone = timeZone
        self.isFriday = isFriday
        self.entries = entries
    }

    public func entry(for kind: PrayerKind) -> PrayerEntry? {
        entries.first { $0.kind == kind }
    }

    /// Entries filtered to those enabled in user settings.
    public func trackedEntries(using settings: AppSettings) -> [PrayerEntry] {
        entries.filter { settings.isTracked($0.kind) }
    }

    /// Strictly the 5 obligatory prayers.
    public var fardhuEntries: [PrayerEntry] {
        entries.filter { $0.kind.isFardhu }
    }
}

/// Two-day window (today + tomorrow) so next-prayer queries wrap cleanly past Isya.
public struct PrayerScheduleWindow: Equatable, Sendable {
    public let today: DayPrayerSchedule
    public let tomorrow: DayPrayerSchedule

    public init(today: DayPrayerSchedule, tomorrow: DayPrayerSchedule) {
        self.today = today
        self.tomorrow = tomorrow
    }

    /// Next upcoming entry among user-enabled times (falls through to tomorrow's first enabled entry after Isya).
    public func nextTrackedEntry(after now: Date, settings: AppSettings) -> PrayerEntry? {
        let combined = today.trackedEntries(using: settings) + tomorrow.trackedEntries(using: settings)
        return combined.first { $0.time > now }
    }

    /// Next upcoming Fardhu prayer (used for Smart Shalat-Aware Focus guard and pill default display).
    public func nextFardhu(after now: Date) -> PrayerEntry? {
        let combined = today.fardhuEntries + tomorrow.fardhuEntries
        return combined.first { $0.time > now }
    }

    /// Next upcoming prayer shown on the pill (tracks Fardhu prayers by default, or enabled optional times if sooner).
    public func nextDisplayPrayer(after now: Date, settings: AppSettings) -> PrayerEntry? {
        // Show the next Fardhu prayer on the pill so the primary display always shows an obligatory prayer,
        // while optional times (Imsak, Sunrise, Dhuha) appear in the schedule and notifications.
        nextFardhu(after: now)
    }

    /// Most recently started Fardhu prayer today (if any).
    public func currentFardhu(at now: Date) -> PrayerEntry? {
        today.fardhuEntries.last { $0.time <= now }
    }
}

/// Wraps Adhan-Swift to calculate accurate, time-zone-aware daily prayer schedules completely offline.
public struct PrayerCalculator: Sendable {
    public init() {}

    /// Builds today's and tomorrow's schedule for the given wall-clock instant, location, and settings.
    public func scheduleWindow(for date: Date, settings: AppSettings) -> PrayerScheduleWindow? {
        let tz = settings.location.timeZone
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = tz

        let todayComponents = calendar.dateComponents([.year, .month, .day], from: date)
        guard let startOfToday = calendar.date(from: todayComponents),
              let tomorrowDate = calendar.date(byAdding: .day, value: 1, to: startOfToday) else {
            return nil
        }

        let tomorrowComponents = calendar.dateComponents([.year, .month, .day], from: tomorrowDate)
        guard let todaySchedule = daySchedule(for: todayComponents, settings: settings),
              let tomorrowSchedule = daySchedule(for: tomorrowComponents, settings: settings) else {
            return nil
        }

        return PrayerScheduleWindow(today: todaySchedule, tomorrow: tomorrowSchedule)
    }

    /// Computes a full day's prayer entries for a calendar date in the location's time zone.
    public func daySchedule(for dateComponents: DateComponents, settings: AppSettings) -> DayPrayerSchedule? {
        let loc = settings.location
        let tz = loc.timeZone
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = tz

        guard let localNoon = calendar.date(from: DateComponents(
            year: dateComponents.year,
            month: dateComponents.month,
            day: dateComponents.day,
            hour: 12
        )) else {
            return nil
        }

        let weekday = calendar.component(.weekday, from: localNoon)
        let isFriday = (weekday == 6) // Gregorian Friday

        let coordinates = Coordinates(latitude: loc.latitude, longitude: loc.longitude)
        let params = makeParameters(for: settings, latitude: loc.latitude)

        guard let adhanTimes = PrayerTimes(
            coordinates: coordinates,
            date: dateComponents,
            calculationParameters: params
        ) else {
            return nil
        }

        // Validate monotonic sanity across the 5 obligatory prayers.
        guard adhanTimes.fajr < adhanTimes.sunrise,
              adhanTimes.sunrise < adhanTimes.dhuhr,
              adhanTimes.dhuhr < adhanTimes.asr,
              adhanTimes.asr < adhanTimes.maghrib,
              adhanTimes.maghrib < adhanTimes.isha else {
            return nil
        }

        // Imsak: 10 minutes before Subuh (standard Indonesian/SE Asian convention).
        let imsak = adhanTimes.fajr.addingTimeInterval(-10 * 60)
        // Dhuha: 20 minutes after Sunrise (conservative safe start after sun rises ~4.5°).
        let dhuha = adhanTimes.sunrise.addingTimeInterval(20 * 60)

        let entries: [PrayerEntry] = [
            PrayerEntry(kind: .imsak, time: imsak),
            PrayerEntry(kind: .fajr, time: adhanTimes.fajr),
            PrayerEntry(kind: .sunrise, time: adhanTimes.sunrise),
            PrayerEntry(kind: .dhuha, time: dhuha),
            PrayerEntry(kind: .dhuhr, time: adhanTimes.dhuhr, isJumuah: isFriday),
            PrayerEntry(kind: .asr, time: adhanTimes.asr),
            PrayerEntry(kind: .maghrib, time: adhanTimes.maghrib),
            PrayerEntry(kind: .isha, time: adhanTimes.isha)
        ]

        return DayPrayerSchedule(
            dateComponents: dateComponents,
            timeZone: tz,
            isFriday: isFriday,
            entries: entries
        )
    }

    private func makeParameters(for settings: AppSettings, latitude: Double) -> CalculationParameters {
        var params: CalculationParameters
        var presetOffset = PrayerMinuteOffsets()

        switch settings.calculationPreset {
        case .kemenagRI:
            // Kemenag RI: Fajr 20°, Isha 18°, Shafi'i, +2 min ihtiyat (Singapore base has dhuhr +1, rounding up).
            params = CalculationMethod.singapore.params
            params.rounding = .nearest
            presetOffset = PrayerMinuteOffsets(fajr: 2, sunrise: -2, dhuhr: 1, asr: 2, maghrib: 2, isha: 2)
        case .singaporeMUIS:
            params = CalculationMethod.singapore.params
        case .malaysiaJAKIM:
            params = CalculationMethod.singapore.params
            presetOffset = PrayerMinuteOffsets(fajr: 2, sunrise: 0, dhuhr: 1, asr: 2, maghrib: 2, isha: 2)
        case .muslimWorldLeague:
            params = CalculationMethod.muslimWorldLeague.params
        case .northAmericaISNA:
            params = CalculationMethod.northAmerica.params
        case .ummAlQura:
            params = CalculationMethod.ummAlQura.params
        case .egyptian:
            params = CalculationMethod.egyptian.params
        case .karachi:
            params = CalculationMethod.karachi.params
        case .moonsightingCommittee:
            params = CalculationMethod.moonsightingCommittee.params
        case .dubai:
            params = CalculationMethod.dubai.params
        case .turkey:
            params = CalculationMethod.turkey.params
        }

        params.madhab = (settings.asrSchool == .hanafi) ? .hanafi : .shafi

        switch settings.highLatitudeRule {
        case .automatic:
            params.highLatitudeRule = abs(latitude) > 48.0 ? .seventhOfTheNight : .middleOfTheNight
        case .middleOfTheNight:
            params.highLatitudeRule = .middleOfTheNight
        case .seventhOfTheNight:
            params.highLatitudeRule = .seventhOfTheNight
        case .twilightAngle:
            params.highLatitudeRule = .twilightAngle
        }

        let user = settings.minuteOffsets.clamped()
        params.adjustments = PrayerAdjustments(
            fajr: presetOffset.fajr + user.fajr,
            sunrise: presetOffset.sunrise + user.sunrise,
            dhuhr: presetOffset.dhuhr + user.dhuhr,
            asr: presetOffset.asr + user.asr,
            maghrib: presetOffset.maghrib + user.maghrib,
            isha: presetOffset.isha + user.isha
        )

        return params
    }
}
