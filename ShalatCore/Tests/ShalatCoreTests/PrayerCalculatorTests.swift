import Foundation
import Testing
@testable import ShalatCore

@Suite("PrayerCalculator")
struct PrayerCalculatorTests {
    private let calculator = PrayerCalculator()

    @Test("Jakarta Kemenag RI December schedule is monotonic and accurate")
    func jakartaKemenagDecember() throws {
        let settings = AppSettings(
            location: .jakarta,
            calculationPreset: .kemenagRI,
            asrSchool: .shafii
        )
        let comps = DateComponents(year: 2026, month: 12, day: 17)
        let schedule = try #require(calculator.daySchedule(for: comps, settings: settings))

        #expect(schedule.timeZone.identifier == "Asia/Jakarta")
        #expect(schedule.isFriday == false) // 2026-12-17 is Thursday

        let imsak = try #require(schedule.entry(for: .imsak)?.time)
        let fajr = try #require(schedule.entry(for: .fajr)?.time)
        let sunrise = try #require(schedule.entry(for: .sunrise)?.time)
        let dhuha = try #require(schedule.entry(for: .dhuha)?.time)
        let dhuhr = try #require(schedule.entry(for: .dhuhr)?.time)
        let asr = try #require(schedule.entry(for: .asr)?.time)
        let maghrib = try #require(schedule.entry(for: .maghrib)?.time)
        let isha = try #require(schedule.entry(for: .isha)?.time)

        #expect(imsak < fajr)
        #expect(fajr < sunrise)
        #expect(sunrise < dhuha)
        #expect(dhuha < dhuhr)
        #expect(dhuhr < asr)
        #expect(asr < maghrib)
        #expect(maghrib < isha)

        #expect(Int(fajr.timeIntervalSince(imsak)) == 600)
        #expect(Int(dhuha.timeIntervalSince(sunrise)) == 1200)

        // Verify local Jakarta hours match official Kemenag December bounds
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = schedule.timeZone
        #expect(cal.component(.hour, from: fajr) == 4)
        #expect(cal.component(.hour, from: dhuhr) == 11)
        #expect(cal.component(.hour, from: asr) == 15)
        #expect(cal.component(.hour, from: maghrib) == 18)
        #expect(cal.component(.hour, from: isha) == 19)
    }

    @Test("Friday detects Jumu'ah on Dhuhr entry")
    func fridayDetection() throws {
        let settings = AppSettings(location: .jakarta)
        let friday = DateComponents(year: 2026, month: 12, day: 18) // Friday
        let schedule = try #require(calculator.daySchedule(for: friday, settings: settings))

        #expect(schedule.isFriday == true)
        let dhuhr = try #require(schedule.entry(for: .dhuhr))
        #expect(dhuhr.isJumuah == true)
        let asr = try #require(schedule.entry(for: .asr))
        #expect(asr.isJumuah == false)
    }

    @Test("High-latitude summer solstice (London) produces valid monotonic times")
    func londonSummerSolstice() throws {
        let london = SavedLocation(
            cityName: "London",
            countryName: "United Kingdom",
            latitude: 51.51,
            longitude: -0.13,
            timeZoneIdentifier: "Europe/London"
        )
        let settings = AppSettings(
            location: london,
            calculationPreset: .muslimWorldLeague,
            highLatitudeRule: .automatic
        )
        let solstice = DateComponents(year: 2026, month: 6, day: 21)
        let schedule = try #require(calculator.daySchedule(for: solstice, settings: settings))

        let fajr = try #require(schedule.entry(for: .fajr)?.time)
        let isha = try #require(schedule.entry(for: .isha)?.time)
        #expect(fajr < isha)
    }

    @Test("Per-prayer offsets shift computed times accurately")
    func minuteOffsets() throws {
        let base = AppSettings(location: .jakarta)
        let shifted = AppSettings(
            location: .jakarta,
            minuteOffsets: PrayerMinuteOffsets(maghrib: 5)
        )
        let comps = DateComponents(year: 2026, month: 12, day: 17)
        let baseSchedule = try #require(calculator.daySchedule(for: comps, settings: base))
        let shiftedSchedule = try #require(calculator.daySchedule(for: comps, settings: shifted))

        let baseMaghrib = try #require(baseSchedule.entry(for: .maghrib)?.time)
        let shiftedMaghrib = try #require(shiftedSchedule.entry(for: .maghrib)?.time)
        #expect(Int(shiftedMaghrib.timeIntervalSince(baseMaghrib)) == 300)
    }
}
