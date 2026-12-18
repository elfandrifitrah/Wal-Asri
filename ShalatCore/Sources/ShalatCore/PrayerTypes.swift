import Foundation

/// All daily Islamic prayer and reference times supported by Wal-Asri.
public enum PrayerKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case imsak
    case fajr
    case sunrise
    case dhuha
    case dhuhr
    case asr
    case maghrib
    case isha

    public var id: String { rawValue }

    /// Only the 5 obligatory (Fardhu) prayers pause or trim Focus sessions.
    public var isFardhu: Bool {
        switch self {
        case .fajr, .dhuhr, .asr, .maghrib, .isha:
            return true
        case .imsak, .sunrise, .dhuha:
            return false
        }
    }

    /// SF Symbol name representing the time of day without relying on text alone.
    public var sfSymbolName: String {
        switch self {
        case .imsak:   return "moon.haze"
        case .fajr:    return "sun.horizon"
        case .sunrise: return "sunrise"
        case .dhuha:   return "sun.min"
        case .dhuhr:   return "sun.max.fill"
        case .asr:     return "sun.haze.fill"
        case .maghrib: return "sunset.fill"
        case .isha:    return "moon.stars.fill"
        }
    }
}

/// Supported regional prayer time calculation presets.
public enum CalculationPreset: String, Codable, CaseIterable, Sendable, Identifiable {
    case kemenagRI
    case singaporeMUIS
    case malaysiaJAKIM
    case muslimWorldLeague
    case northAmericaISNA
    case ummAlQura
    case egyptian
    case karachi
    case moonsightingCommittee
    case dubai
    case turkey

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .kemenagRI:             return "Kemenag RI (Indonesia)"
        case .singaporeMUIS:         return "MUIS (Singapore)"
        case .malaysiaJAKIM:         return "JAKIM (Malaysia)"
        case .muslimWorldLeague:     return "Muslim World League (MWL)"
        case .northAmericaISNA:      return "ISNA (North America)"
        case .ummAlQura:             return "Umm al-Qura (Makkah)"
        case .egyptian:              return "Egyptian General Authority"
        case .karachi:               return "Univ. of Islamic Sciences, Karachi"
        case .moonsightingCommittee: return "Moonsighting Committee"
        case .dubai:                 return "Dubai (UAE)"
        case .turkey:                return "Diyanet (Turkey)"
        }
    }
}

/// Juristic school for Asr shadow length.
public enum AsrSchool: String, Codable, CaseIterable, Sendable, Identifiable {
    case shafii
    case hanafi

    public var id: String { rawValue }
}

/// High-latitude rule for locations above ~48° N/S where twilight may persist all night.
public enum HighLatRule: String, Codable, CaseIterable, Sendable, Identifiable {
    case automatic
    case middleOfTheNight
    case seventhOfTheNight
    case twilightAngle

    public var id: String { rawValue }
}

/// Location stored with coordinates rounded to 2 decimal places (~1.1 km) for privacy.
public struct SavedLocation: Codable, Equatable, Hashable, Sendable {
    public let cityName: String
    public let countryName: String
    public let latitude: Double
    public let longitude: Double
    public let timeZoneIdentifier: String

    public init(
        cityName: String,
        countryName: String,
        latitude: Double,
        longitude: Double,
        timeZoneIdentifier: String
    ) {
        self.cityName = String(cityName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        self.countryName = String(countryName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        // Clamp to valid Earth bounds and round to 2 decimal places (~1.1 km).
        let clampedLat = min(89.9, max(-89.9, latitude))
        let clampedLon = min(180.0, max(-180.0, longitude))
        self.latitude = (clampedLat * 100.0).rounded() / 100.0
        self.longitude = (clampedLon * 100.0).rounded() / 100.0
        self.timeZoneIdentifier = TimeZone(identifier: timeZoneIdentifier)?.identifier ?? TimeZone.current.identifier
    }

    public var timeZone: TimeZone {
        TimeZone(identifier: timeZoneIdentifier) ?? .current
    }

    public var displayLabel: String {
        if countryName.isEmpty { return cityName }
        return "\(cityName), \(countryName)"
    }

    /// Default location (Jakarta, Indonesia).
    public static let jakarta = SavedLocation(
        cityName: "Jakarta",
        countryName: "Indonesia",
        latitude: -6.21,
        longitude: 106.85,
        timeZoneIdentifier: "Asia/Jakarta"
    )

    /// Built-in offline fallback cities so the app works completely offline without GPS.
    public static let offlineCities: [SavedLocation] = [
        .jakarta,
        SavedLocation(cityName: "Bekasi", countryName: "Indonesia", latitude: -6.24, longitude: 107.00, timeZoneIdentifier: "Asia/Jakarta"),
        SavedLocation(cityName: "Bandung", countryName: "Indonesia", latitude: -6.91, longitude: 107.61, timeZoneIdentifier: "Asia/Jakarta"),
        SavedLocation(cityName: "Surabaya", countryName: "Indonesia", latitude: -7.25, longitude: 112.75, timeZoneIdentifier: "Asia/Jakarta"),
        SavedLocation(cityName: "Yogyakarta", countryName: "Indonesia", latitude: -7.80, longitude: 110.37, timeZoneIdentifier: "Asia/Jakarta"),
        SavedLocation(cityName: "Medan", countryName: "Indonesia", latitude: 3.60, longitude: 98.67, timeZoneIdentifier: "Asia/Jakarta"),
        SavedLocation(cityName: "Makassar", countryName: "Indonesia", latitude: -5.14, longitude: 119.43, timeZoneIdentifier: "Asia/Makassar"),
        SavedLocation(cityName: "Denpasar", countryName: "Indonesia", latitude: -8.67, longitude: 115.21, timeZoneIdentifier: "Asia/Makassar"),
        SavedLocation(cityName: "Singapore", countryName: "Singapore", latitude: 1.35, longitude: 103.82, timeZoneIdentifier: "Asia/Singapore"),
        SavedLocation(cityName: "Kuala Lumpur", countryName: "Malaysia", latitude: 3.14, longitude: 101.69, timeZoneIdentifier: "Asia/Kuala_Lumpur"),
        SavedLocation(cityName: "Makkah", countryName: "Saudi Arabia", latitude: 21.42, longitude: 39.83, timeZoneIdentifier: "Asia/Riyadh"),
        SavedLocation(cityName: "Madinah", countryName: "Saudi Arabia", latitude: 24.47, longitude: 39.61, timeZoneIdentifier: "Asia/Riyadh"),
        SavedLocation(cityName: "Cairo", countryName: "Egypt", latitude: 30.04, longitude: 31.24, timeZoneIdentifier: "Africa/Cairo"),
        SavedLocation(cityName: "Istanbul", countryName: "Turkey", latitude: 41.01, longitude: 28.98, timeZoneIdentifier: "Europe/Istanbul"),
        SavedLocation(cityName: "London", countryName: "United Kingdom", latitude: 51.51, longitude: -0.13, timeZoneIdentifier: "Europe/London"),
        SavedLocation(cityName: "New York", countryName: "United States", latitude: 40.71, longitude: -74.01, timeZoneIdentifier: "America/New_York"),
        SavedLocation(cityName: "Tokyo", countryName: "Japan", latitude: 35.68, longitude: 139.65, timeZoneIdentifier: "Asia/Tokyo"),
        SavedLocation(cityName: "Sydney", countryName: "Australia", latitude: -33.87, longitude: 151.21, timeZoneIdentifier: "Australia/Sydney"),
    ]
}
