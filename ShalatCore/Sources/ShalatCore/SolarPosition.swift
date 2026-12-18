import Foundation

/// Real-time astronomical subsolar position and local solar elevation
/// used to orient Earth's live day/night terminator accurately.
public struct SubsolarPoint: Equatable, Sendable {
    /// Solar declination in degrees (-23.44° to +23.44°).
    public let latitude: Double
    /// Subsolar longitude in degrees (-180° to +180°, east positive).
    public let longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

public enum SolarPosition {
    /// Computes the exact subsolar point (latitude, longitude in degrees) on Earth for any UTC instant.
    public static func subsolarPoint(for date: Date) -> SubsolarPoint {
        // Julian Day from Unix epoch (2440587.5 = 1970-01-01 00:00:00 UTC)
        let jd = date.timeIntervalSince1970 / 86400.0 + 2440587.5
        // Days since J2000.0 (2000-01-01 12:00:00 TT)
        let n = jd - 2451545.0

        // Mean longitude (L) and mean anomaly (g) of the Sun in degrees
        let L = normalize360(280.460 + 0.9856474 * n)
        let g = normalize360(357.528 + 0.9856003 * n)
        let gRad = g * .pi / 180.0

        // Ecliptic longitude (lambda) and obliquity of the ecliptic (epsilon)
        let lambda = normalize360(L + 1.915 * sin(gRad) + 0.020 * sin(2.0 * gRad))
        let lambdaRad = lambda * .pi / 180.0
        let epsilon = (23.439 - 0.0000004 * n) * .pi / 180.0

        // Right ascension (RA) and declination (delta)
        let sinDecl = sin(epsilon) * sin(lambdaRad)
        let declDeg = asin(max(-1.0, min(1.0, sinDecl))) * 180.0 / .pi

        let raRad = atan2(cos(epsilon) * sin(lambdaRad), cos(lambdaRad))
        let raDeg = normalize360(raRad * 180.0 / .pi)

        // Greenwich Mean Sidereal Time (GMST) in degrees
        let gmst = normalize360(280.46061837 + 360.98564736629 * n)

        // Subsolar longitude = RA - GMST wrapped to [-180, +180]
        var lon = (raDeg - gmst).truncatingRemainder(dividingBy: 360.0)
        if lon > 180.0 { lon -= 360.0 }
        if lon < -180.0 { lon += 360.0 }

        return SubsolarPoint(latitude: declDeg, longitude: lon)
    }

    /// Computes local solar elevation angle in degrees (-90° midnight nadir to +90° zenith).
    public static func solarElevation(latitude: Double, longitude: Double, at date: Date) -> Double {
        let sun = subsolarPoint(for: date)
        let lat1 = latitude * .pi / 180.0
        let lat2 = sun.latitude * .pi / 180.0
        let dLon = (longitude - sun.longitude) * .pi / 180.0
        let sinAlt = sin(lat1) * sin(lat2) + cos(lat1) * cos(lat2) * cos(dLon)
        return asin(max(-1.0, min(1.0, sinAlt))) * 180.0 / .pi
    }

    private static func normalize360(_ angle: Double) -> Double {
        let m = angle.truncatingRemainder(dividingBy: 360.0)
        return m < 0 ? m + 360.0 : m
    }
}
