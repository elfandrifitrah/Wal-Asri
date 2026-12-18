import Foundation
import os
import ShalatCore
import UserNotifications

/// Pre-schedules upcoming prayer notifications via UNCalendarNotificationTrigger (capped < 64)
/// and delivers instant banners for missed prayers or completed Focus sessions.
@MainActor
final class NotificationScheduler {
    private let logger = Logger(subsystem: "com.tristanarkanantapratama.walasri", category: "Notifications")
    private let planner = AlertPlanner()

    /// UNUserNotificationCenter requires a real app bundle identifier; safely no-op in raw CLI runs.
    private var center: UNUserNotificationCenter? {
        guard Bundle.main.bundleIdentifier != nil else { return nil }
        return UNUserNotificationCenter.current()
    }

    func requestAuthorization() async -> Bool {
        guard let center else { return false }
        do {
            return try await center.requestAuthorization(options: [.alert, .sound])
        } catch {
            logger.error("Notification auth failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    func rescheduleUpcoming(settings: AppSettings, now: Date = Date()) {
        guard let center else { return }
        center.removeAllPendingNotificationRequests()

        let alerts = planner.upcomingAlerts(from: now, settings: settings, daysAhead: 7)
        let tz = settings.location.timeZone
        let isMutedNow = settings.isMuted(at: now)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current

        for alert in alerts {
            let content = UNMutableNotificationContent()
            let prayerName = L10n.prayerName(alert.prayerKind, isJumuah: alert.isJumuah)
            let clockText = L10n.formatClock(alert.prayerTime, timeZone: tz, preference: settings.timeFormat)

            switch alert.alertKind {
            case .preReminder:
                content.title = L10n.tr("alert.pre_reminder", prayerName, alert.leadMinutes)
                content.body = "\(prayerName) · \(clockText)"
            case .onTime:
                content.title = L10n.tr("alert.time_for", prayerName)
                content.body = clockText
            }

            let mutedAtFire: Bool = {
                if settings.muteIndefinitely { return true }
                if let until = settings.muteUntil { return until > alert.fireDate }
                return isMutedNow && alert.fireDate <= now
            }()

            if !mutedAtFire && settings.alertStyle == .chime {
                content.sound = UNNotificationSound(named: UNNotificationSoundName("chime.caf"))
            } else {
                content.sound = nil
            }

            let comps = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: alert.fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            let req = UNNotificationRequest(identifier: "prayer.\(alert.id)", content: content, trigger: trigger)
            center.add(req) { [logger] err in
                if let err {
                    logger.error("Failed scheduling notification: \(err.localizedDescription, privacy: .public)")
                }
            }
        }
    }

    /// Silent banner shown if the Mac was asleep when prayer time passed (> 2 min late).
    func deliverSilentMissed(alert: ScheduledPrayerAlert, settings: AppSettings) {
        guard let center else { return }
        let prayerName = L10n.prayerName(alert.prayerKind, isJumuah: alert.isJumuah)
        let clockText = L10n.formatClock(alert.prayerTime, timeZone: settings.location.timeZone, preference: settings.timeFormat)

        let content = UNMutableNotificationContent()
        content.title = L10n.tr("alert.missed_title", prayerName, clockText)
        content.body = L10n.tr("alert.missed_body")
        content.sound = nil

        let req = UNNotificationRequest(identifier: "missed.\(alert.id)", content: content, trigger: nil)
        center.add(req)
    }

    func deliverFocusCompletion(event: FocusCompletionEvent, settings: AppSettings, playSound: Bool) {
        guard let center else { return }
        let content = UNMutableNotificationContent()
        switch event {
        case .focusCompleted(let nextPhase):
            let restMins = (nextPhase == .longRest) ? settings.longRestMinutes : settings.shortRestMinutes
            content.title = L10n.tr("alert.focus_done_title")
            content.body = L10n.tr("alert.focus_done_body", restMins)
        case .restCompleted:
            content.title = L10n.tr("alert.rest_done_title")
            content.body = L10n.tr("alert.rest_done_body")
        }
        content.sound = playSound ? UNNotificationSound(named: UNNotificationSoundName("chime.caf")) : nil
        let req = UNNotificationRequest(identifier: "focus.\(UUID().uuidString)", content: content, trigger: nil)
        center.add(req)
    }
}
