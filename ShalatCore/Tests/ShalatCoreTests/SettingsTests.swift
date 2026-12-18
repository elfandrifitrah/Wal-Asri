import Foundation
import Testing
@testable import ShalatCore

@Suite("Settings & Security Clamping")
struct SettingsTests {
    @Test("SavedLocation rounds coordinates to 2 decimal places and clamps bounds")
    func locationRoundingAndClamping() {
        let loc = SavedLocation(
            cityName: "Jakarta",
            countryName: "Indonesia",
            latitude: -6.2087634,
            longitude: 106.845599,
            timeZoneIdentifier: "Asia/Jakarta"
        )
        #expect(loc.latitude == -6.21)
        #expect(loc.longitude == 106.85)

        let wild = SavedLocation(
            cityName: "Nowhere",
            countryName: "",
            latitude: 999,
            longitude: -999,
            timeZoneIdentifier: "Invalid/Zone"
        )
        #expect(wild.latitude <= 89.9)
        #expect(wild.longitude >= -180.0)
    }

    @Test("Out-of-range settings clamp safely and corrupt UserDefaults falls back cleanly")
    func clampingAndCorruptFallback() throws {
        let raw = AppSettings(
            minuteOffsets: PrayerMinuteOffsets(fajr: 99, maghrib: -120),
            focusMinutes: 0,
            shortRestMinutes: 500,
            pillOpacity: 0.01
        )
        #expect(raw.minuteOffsets.fajr == 30)
        #expect(raw.minuteOffsets.maghrib == -30)
        #expect(raw.focusMinutes == 1)
        #expect(raw.shortRestMinutes == 60)
        #expect(raw.pillOpacity == 0.30)

        let suiteName = "walasri.test.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // Inject corrupt JSON bytes
        defaults.set(Data("not valid json {{{".utf8), forKey: "walasri.settings.v1")
        let store = SettingsStore(userDefaults: defaults)
        let loaded = store.loadSettings()
        #expect(loaded == AppSettings())
    }
}
