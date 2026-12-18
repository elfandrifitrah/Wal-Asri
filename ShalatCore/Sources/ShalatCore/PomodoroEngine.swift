import Foundation

/// Active phase of the Focus / Rest timer.
public enum FocusPhase: String, Codable, Equatable, Sendable {
    case focus
    case shortRest
    case longRest
}

/// Execution status of the Focus timer.
public enum FocusStatus: String, Codable, Equatable, Sendable {
    case idle
    case running
    case paused
    case pausedForPrayer
}

/// Returned when starting a Focus session would cross an upcoming Fardhu prayer.
public struct PrayerOverlapWarning: Equatable, Sendable {
    public let prayer: PrayerEntry
    public let trimmedDuration: TimeInterval
    public let requestedDuration: TimeInterval
    public let minutesCutShort: Int

    public init(prayer: PrayerEntry, trimmedDuration: TimeInterval, requestedDuration: TimeInterval) {
        self.prayer = prayer
        self.trimmedDuration = trimmedDuration
        self.requestedDuration = requestedDuration
        self.minutesCutShort = max(1, Int(((requestedDuration - trimmedDuration) / 60.0).rounded()))
    }
}

/// Snapshot saved on start/pause/phase change so state survives quit, crash, or relaunch.
public struct FocusSnapshot: Codable, Equatable, Sendable {
    public var phase: FocusPhase
    public var status: FocusStatus
    public var totalDuration: TimeInterval
    public var remainingWhenPaused: TimeInterval
    public var endDate: Date?
    public var taskLabel: String
    public var completedFocusToday: Int
    public var completedDayStamp: String
    public var pausedPrayerKind: PrayerKind?

    public init(
        phase: FocusPhase = .focus,
        status: FocusStatus = .idle,
        totalDuration: TimeInterval = 25 * 60,
        remainingWhenPaused: TimeInterval = 25 * 60,
        endDate: Date? = nil,
        taskLabel: String = "",
        completedFocusToday: Int = 0,
        completedDayStamp: String = "",
        pausedPrayerKind: PrayerKind? = nil
    ) {
        self.phase = phase
        self.status = status
        self.totalDuration = max(60, totalDuration)
        self.remainingWhenPaused = max(0, remainingWhenPaused)
        self.endDate = endDate
        self.taskLabel = String(taskLabel.prefix(80))
        self.completedFocusToday = max(0, completedFocusToday)
        self.completedDayStamp = completedDayStamp
        self.pausedPrayerKind = pausedPrayerKind
    }
}

/// Undo state kept briefly (5 seconds) after Reset so accidental taps never lose progress.
public struct FocusUndoState: Equatable, Sendable {
    public let snapshot: FocusSnapshot
    public let expiresAt: Date
}

/// Events emitted when the Focus engine changes state.
public enum FocusCompletionEvent: Equatable, Sendable {
    case focusCompleted(nextPhase: FocusPhase)
    case restCompleted
}

/// Deadline-based Focus/Rest state machine with Shalat overlap guard, auto-pause at Fardhu,
/// 5-second reset undo, and daily counter reset.
public final class PomodoroEngine: @unchecked Sendable {
    public private(set) var snapshot: FocusSnapshot
    public private(set) var undoState: FocusUndoState?

    public init(restored: FocusSnapshot? = nil, settings: AppSettings = AppSettings(), now: Date = Date()) {
        let dayStamp = Self.dayStamp(for: now)
        if var restored = restored {
            if restored.completedDayStamp != dayStamp {
                restored.completedFocusToday = 0
                restored.completedDayStamp = dayStamp
            }
            // If a running session already expired while the app was closed, reset cleanly to idle.
            if restored.status == .running, let end = restored.endDate, end <= now {
                restored.status = .idle
                restored.endDate = nil
                restored.remainingWhenPaused = Self.duration(for: restored.phase, settings: settings)
                restored.totalDuration = restored.remainingWhenPaused
            }
            self.snapshot = restored
        } else {
            let dur = TimeInterval(settings.focusMinutes * 60)
            self.snapshot = FocusSnapshot(
                phase: .focus,
                status: .idle,
                totalDuration: dur,
                remainingWhenPaused: dur,
                endDate: nil,
                taskLabel: "",
                completedFocusToday: 0,
                completedDayStamp: dayStamp,
                pausedPrayerKind: nil
            )
        }
    }

    /// Wall-clock remaining seconds at `now`. Never drifts across App Nap or sleep.
    public func remaining(at now: Date) -> TimeInterval {
        switch snapshot.status {
        case .running:
            guard let end = snapshot.endDate else { return snapshot.remainingWhenPaused }
            return max(0, end.timeIntervalSince(now))
        case .idle, .paused, .pausedForPrayer:
            return max(0, snapshot.remainingWhenPaused)
        }
    }

    /// Progress from 0.0 (start) to 1.0 (finished) for the Focus ring.
    public func progress(at now: Date) -> Double {
        guard snapshot.totalDuration > 0 else { return 0 }
        let rem = remaining(at: now)
        return min(1.0, max(0.0, 1.0 - (rem / snapshot.totalDuration)))
    }

    /// Checks whether starting a Focus session now would cross the next Fardhu prayer.
    /// Returns nil if Rest phase, if guard is disabled, if prayer is < 60s away, or if there is no overlap.
    public func checkOverlap(
        nextFardhu: PrayerEntry?,
        settings: AppSettings,
        now: Date
    ) -> PrayerOverlapWarning? {
        guard settings.smartShalatGuardEnabled,
              snapshot.phase == .focus,
              snapshot.status == .idle,
              let prayer = nextFardhu else {
            return nil
        }

        let requested = TimeInterval(settings.focusMinutes * 60)
        let untilPrayer = prayer.time.timeIntervalSince(now)
        // Only warn if prayer falls strictly inside the requested session and leaves at least 1 minute to focus.
        guard untilPrayer >= 60, untilPrayer < requested else {
            return nil
        }
        return PrayerOverlapWarning(
            prayer: prayer,
            trimmedDuration: floor(untilPrayer),
            requestedDuration: requested
        )
    }

    /// Starts or resumes the timer. Pass `overrideDuration` to trim Focus to end at Adzan.
    public func start(
        settings: AppSettings,
        now: Date,
        overrideDuration: TimeInterval? = nil
    ) {
        rollDayIfNeeded(now: now)
        undoState = nil

        switch snapshot.status {
        case .idle:
            let duration = max(60, overrideDuration ?? Self.duration(for: snapshot.phase, settings: settings))
            snapshot.totalDuration = duration
            snapshot.remainingWhenPaused = duration
            snapshot.endDate = now.addingTimeInterval(duration)
            snapshot.status = .running
            snapshot.pausedPrayerKind = nil
        case .paused, .pausedForPrayer:
            let duration = max(1, overrideDuration ?? snapshot.remainingWhenPaused)
            if overrideDuration != nil {
                snapshot.totalDuration = duration
            }
            snapshot.remainingWhenPaused = duration
            snapshot.endDate = now.addingTimeInterval(duration)
            snapshot.status = .running
            snapshot.pausedPrayerKind = nil
        case .running:
            break
        }
    }

    /// Pauses an active timer manually.
    public func pause(now: Date) {
        guard snapshot.status == .running else { return }
        snapshot.remainingWhenPaused = remaining(at: now)
        snapshot.endDate = nil
        snapshot.status = .paused
        snapshot.pausedPrayerKind = nil
    }

    /// Automatically pauses an active Focus session when a Fardhu prayer arrives.
    /// Returns true if Focus was running and got paused.
    @discardableResult
    public func pauseForPrayer(_ kind: PrayerKind, now: Date) -> Bool {
        guard kind.isFardhu, snapshot.phase == .focus, snapshot.status == .running else {
            return false
        }
        snapshot.remainingWhenPaused = remaining(at: now)
        snapshot.endDate = nil
        snapshot.status = .pausedForPrayer
        snapshot.pausedPrayerKind = kind
        return true
    }

    /// Resets the current session to idle and saves a 5-second Undo snapshot if work was in progress.
    public func reset(settings: AppSettings, now: Date) {
        rollDayIfNeeded(now: now)
        if snapshot.status != .idle {
            var capture = snapshot
            if capture.status == .running {
                capture.remainingWhenPaused = remaining(at: now)
                capture.endDate = nil
                capture.status = .paused
            }
            undoState = FocusUndoState(snapshot: capture, expiresAt: now.addingTimeInterval(5.0))
        }

        let duration = Self.duration(for: snapshot.phase, settings: settings)
        snapshot.status = .idle
        snapshot.endDate = nil
        snapshot.totalDuration = duration
        snapshot.remainingWhenPaused = duration
        snapshot.pausedPrayerKind = nil
    }

    /// Restores the state from before Reset if within the 5-second Undo window.
    @discardableResult
    public func undoReset(now: Date) -> Bool {
        guard let undo = undoState, now <= undo.expiresAt else {
            undoState = nil
            return false
        }
        snapshot = undo.snapshot
        undoState = nil
        return true
    }

    /// Switches phase explicitly (e.g. skipping Rest to start Focus again).
    public func selectPhase(_ phase: FocusPhase, settings: AppSettings, now: Date) {
        rollDayIfNeeded(now: now)
        undoState = nil
        let duration = Self.duration(for: phase, settings: settings)
        snapshot.phase = phase
        snapshot.status = .idle
        snapshot.endDate = nil
        snapshot.totalDuration = duration
        snapshot.remainingWhenPaused = duration
        snapshot.pausedPrayerKind = nil
    }

    /// Updates optional one-line task label (clamped to 80 chars).
    public func setTaskLabel(_ text: String) {
        snapshot.taskLabel = String(text.trimmingCharacters(in: .newlines).prefix(80))
    }

    /// Updates idle duration immediately when user edits Focus/Rest length in Settings.
    public func syncDurationsWithSettings(_ settings: AppSettings) {
        guard snapshot.status == .idle else { return }
        let dur = Self.duration(for: snapshot.phase, settings: settings)
        snapshot.totalDuration = dur
        snapshot.remainingWhenPaused = dur
    }

    /// Checks whether a running timer has reached its wall-clock deadline.
    @discardableResult
    public func evaluateCompletion(settings: AppSettings, now: Date) -> FocusCompletionEvent? {
        rollDayIfNeeded(now: now)
        if let undo = undoState, now > undo.expiresAt {
            undoState = nil
        }

        guard snapshot.status == .running, let end = snapshot.endDate, now >= end else {
            return nil
        }

        if snapshot.phase == .focus {
            snapshot.completedFocusToday += 1
            let nextPhase: FocusPhase = (snapshot.completedFocusToday % max(1, settings.sessionsBeforeLongRest) == 0)
                ? .longRest
                : .shortRest
            let nextDur = Self.duration(for: nextPhase, settings: settings)
            snapshot.phase = nextPhase
            snapshot.status = .idle
            snapshot.endDate = nil
            snapshot.totalDuration = nextDur
            snapshot.remainingWhenPaused = nextDur
            snapshot.pausedPrayerKind = nil
            return .focusCompleted(nextPhase: nextPhase)
        } else {
            let nextDur = Self.duration(for: .focus, settings: settings)
            snapshot.phase = .focus
            snapshot.status = .idle
            snapshot.endDate = nil
            snapshot.totalDuration = nextDur
            snapshot.remainingWhenPaused = nextDur
            snapshot.pausedPrayerKind = nil
            return .restCompleted
        }
    }

    /// Resets the daily completed count when crossing midnight.
    public func rollDayIfNeeded(now: Date) {
        let stamp = Self.dayStamp(for: now)
        if snapshot.completedDayStamp != stamp {
            snapshot.completedFocusToday = 0
            snapshot.completedDayStamp = stamp
        }
    }

    public static func duration(for phase: FocusPhase, settings: AppSettings) -> TimeInterval {
        switch phase {
        case .focus:     return TimeInterval(settings.focusMinutes * 60)
        case .shortRest: return TimeInterval(settings.shortRestMinutes * 60)
        case .longRest:  return TimeInterval(settings.longRestMinutes * 60)
        }
    }

    private static func dayStamp(for date: Date) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        let comps = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
    }
}
