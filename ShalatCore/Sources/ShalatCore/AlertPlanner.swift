import Foundation

/// Type of scheduled prayer alert.
public enum PrayerAlertKind: String, Codable, Equatable, Sendable {
    case preReminder
    case onTime
}

/// A single concrete alert scheduled for a future wall-clock instant.
public struct ScheduledPrayerAlert: Equatable, Sendable, Identifiable {
    public let id: String
    public let prayerKind: PrayerKind
    public let alertKind: PrayerAlertKind
    public let fireDate: Date
    public let prayerTime: Date
    public let isJumuah: Bool
    public let leadMinutes: Int

    public init(
        prayerKind: PrayerKind,
        alertKind: PrayerAlertKind,
        fireDate: Date,
        prayerTime: Date,
        isJumuah: Bool,
        leadMinutes: Int
    ) {
        let dayBucket = Int(prayerTime.timeIntervalSince1970 / 60)
        self.id = "\(prayerKind.rawValue)-\(alertKind.rawValue)-\(dayBucket)"
        self.prayerKind = prayerKind
        self.alertKind = alertKind
        self.fireDate = fireDate
        self.prayerTime = prayerTime
        self.isJumuah = isJumuah
        self.leadMinutes = leadMinutes
    }
}

/// Outcome when evaluating whether an alert should fire in-app (with late-wake suppression).
public enum InAppAlertDelivery: Equatable, Sendable {
    /// On time (within 2-minute window): play chime/glow (unless muted) and show prayer card.
    case active(playSound: Bool)
    /// Late after Mac sleep (> 2 minutes late): silent "missed" notice only, never blare audio.
    case missedSilent
}

/// Pure logic planner that computes upcoming alerts (staying safely under macOS's 64-notification limit),
/// handles Friday Jumu'ah earlier reminders, prevents duplicate firing, and suppresses late-wake audio.
public struct AlertPlanner: Sendable {
    /// Maximum number of pre-scheduled notifications (safely below macOS's 64 pending limit).
    public static let maxPendingNotifications = 56
    /// Alerts arriving more than 2 minutes late after sleep/wake are delivered silently as "missed".
    public static let lateWakeThresholdSeconds: TimeInterval = 120

    private let calculator: PrayerCalculator

    public init(calculator: PrayerCalculator = PrayerCalculator()) {
        self.calculator = calculator
    }

    /// Plans upcoming alerts starting after `now` across up to `daysAhead` days (capped at `maxPendingNotifications`).
    public func upcomingAlerts(
        from now: Date,
        settings: AppSettings,
        daysAhead: Int = 7
    ) -> [ScheduledPrayerAlert] {
        let tz = settings.location.timeZone
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = tz

        let startComps = calendar.dateComponents([.year, .month, .day], from: now)
        guard let startOfDay = calendar.date(from: startComps) else { return [] }

        var results: [ScheduledPrayerAlert] = []
        let clampedDays = max(1, min(14, daysAhead))

        for offset in 0..<clampedDays {
            guard let dayDate = calendar.date(byAdding: .day, value: offset, to: startOfDay) else { continue }
            let comps = calendar.dateComponents([.year, .month, .day], from: dayDate)
            guard let schedule = calculator.daySchedule(for: comps, settings: settings) else { continue }

            for entry in schedule.trackedEntries(using: settings) {
                // Pre-reminder (Fardhu prayers only; Friday Dzuhur uses Jumu'ah lead time)
                if entry.kind.isFardhu {
                    let lead = entry.isJumuah ? settings.jumuahPreReminderMinutes : settings.preReminderMinutes
                    if lead > 0 {
                        let preFire = entry.time.addingTimeInterval(-TimeInterval(lead * 60))
                        if preFire > now {
                            results.append(ScheduledPrayerAlert(
                                prayerKind: entry.kind,
                                alertKind: .preReminder,
                                fireDate: preFire,
                                prayerTime: entry.time,
                                isJumuah: entry.isJumuah,
                                leadMinutes: lead
                            ))
                        }
                    }
                }

                // On-time alert
                if entry.time > now {
                    results.append(ScheduledPrayerAlert(
                        prayerKind: entry.kind,
                        alertKind: .onTime,
                        fireDate: entry.time,
                        prayerTime: entry.time,
                        isJumuah: entry.isJumuah,
                        leadMinutes: 0
                    ))
                }
            }
        }

        results.sort { $0.fireDate < $1.fireDate }
        if results.count > Self.maxPendingNotifications {
            return Array(results.prefix(Self.maxPendingNotifications))
        }
        return results
    }

    /// Evaluates how a due alert should be delivered given wall-clock `now`, mute state, and alert style.
    public func deliveryMode(
        for alert: ScheduledPrayerAlert,
        now: Date,
        settings: AppSettings
    ) -> InAppAlertDelivery {
        let lateness = now.timeIntervalSince(alert.fireDate)
        if lateness > Self.lateWakeThresholdSeconds {
            return .missedSilent
        }
        let muted = settings.isMuted(at: now)
        let shouldPlayChime = !muted && (settings.alertStyle == .chime)
        return .active(playSound: shouldPlayChime)
    }
}
