import Foundation
import Testing
@testable import ShalatCore

@Suite("AlertPlanner")
struct AlertPlannerTests {
    @Test("Pre-scheduled alerts cap safely under macOS 64-notification limit")
    func capsUnder64() {
        let planner = AlertPlanner()
        let settings = AppSettings(
            location: .jakarta,
            showImsak: true,
            showSunrise: true,
            showDhuha: true,
            preReminderMinutes: 10
        )
        let alerts = planner.upcomingAlerts(from: Date(timeIntervalSince1970: 1_797_465_600), settings: settings, daysAhead: 7)
        #expect(alerts.count == AlertPlanner.maxPendingNotifications)
        #expect(alerts.count < 64)
    }

    @Test("Friday Dhuhr uses Jumu'ah pre-reminder lead minutes")
    func fridayJumuahLead() throws {
        let planner = AlertPlanner()
        let settings = AppSettings(
            location: .jakarta,
            preReminderMinutes: 10,
            jumuahPreReminderMinutes: 35
        )
        // Friday 2026-12-18 01:00 Asia/Jakarta
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Jakarta")!
        let fridayMorning = try #require(cal.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 1)))

        let alerts = planner.upcomingAlerts(from: fridayMorning, settings: settings, daysAhead: 1)
        let jumuahPre = try #require(alerts.first { $0.prayerKind == .dhuhr && $0.alertKind == .preReminder })
        #expect(jumuahPre.isJumuah == true)
        #expect(jumuahPre.leadMinutes == 35)
        #expect(Int(jumuahPre.prayerTime.timeIntervalSince(jumuahPre.fireDate)) == 35 * 60)
    }

    @Test("Late-wake suppression silences alerts more than 2 minutes late")
    func lateWakeSuppression() {
        let planner = AlertPlanner()
        let fire = Date(timeIntervalSince1970: 1_700_000_000)
        let alert = ScheduledPrayerAlert(
            prayerKind: .maghrib,
            alertKind: .onTime,
            fireDate: fire,
            prayerTime: fire,
            isJumuah: false,
            leadMinutes: 0
        )

        let settingsChime = AppSettings(alertStyle: .chime)
        #expect(planner.deliveryMode(for: alert, now: fire.addingTimeInterval(30), settings: settingsChime) == .active(playSound: true))
        #expect(planner.deliveryMode(for: alert, now: fire.addingTimeInterval(180), settings: settingsChime) == .missedSilent)

        let muted = AppSettings(alertStyle: .chime, muteUntil: fire.addingTimeInterval(3600))
        #expect(planner.deliveryMode(for: alert, now: fire.addingTimeInterval(5), settings: muted) == .active(playSound: false))

        let silentGlow = AppSettings(alertStyle: .silentGlow)
        #expect(planner.deliveryMode(for: alert, now: fire.addingTimeInterval(5), settings: silentGlow) == .active(playSound: false))
    }
}
