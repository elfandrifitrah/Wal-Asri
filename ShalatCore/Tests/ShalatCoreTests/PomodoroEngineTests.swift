import Foundation
import Testing
@testable import ShalatCore

@Suite("PomodoroEngine")
struct PomodoroEngineTests {
    @Test("Wall-clock deadline computes accurate remaining time and progress")
    func wallClockDeadline() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let settings = AppSettings(focusMinutes: 25)
        let engine = PomodoroEngine(settings: settings, now: start)

        engine.start(settings: settings, now: start)
        let tenMinLater = start.addingTimeInterval(10 * 60)

        #expect(Int(engine.remaining(at: tenMinLater)) == 15 * 60)
        #expect(abs(engine.progress(at: tenMinLater) - 0.4) < 0.001)
    }

    @Test("Overlap check warns when Fardhu falls inside Focus window and computes trim")
    func overlapCheck() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let maghrib = PrayerEntry(kind: .maghrib, time: now.addingTimeInterval(12 * 60))
        let settings = AppSettings(focusMinutes: 25, smartShalatGuardEnabled: true)
        let engine = PomodoroEngine(settings: settings, now: now)

        let warning = try #require(engine.checkOverlap(nextFardhu: maghrib, settings: settings, now: now))
        #expect(warning.prayer.kind == .maghrib)
        #expect(Int(warning.trimmedDuration) == 12 * 60)
        #expect(warning.minutesCutShort == 13)

        // When prayer is beyond Focus window, no warning
        let farPrayer = PrayerEntry(kind: .isha, time: now.addingTimeInterval(40 * 60))
        #expect(engine.checkOverlap(nextFardhu: farPrayer, settings: settings, now: now) == nil)
    }

    @Test("Only Fardhu prayers auto-pause active Focus sessions")
    func autoPauseFardhuOnly() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let settings = AppSettings(focusMinutes: 25)
        let engine = PomodoroEngine(settings: settings, now: now)
        engine.start(settings: settings, now: now)

        // Sunrise must not pause Focus
        #expect(engine.pauseForPrayer(.sunrise, now: now.addingTimeInterval(60)) == false)
        #expect(engine.snapshot.status == .running)

        // Maghrib must pause Focus
        #expect(engine.pauseForPrayer(.maghrib, now: now.addingTimeInterval(120)) == true)
        #expect(engine.snapshot.status == .pausedForPrayer)
        #expect(engine.snapshot.pausedPrayerKind == .maghrib)
    }

    @Test("Reset supports 5-second Undo and expires afterward")
    func resetUndoWindow() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let settings = AppSettings(focusMinutes: 25)
        let engine = PomodoroEngine(settings: settings, now: now)
        engine.start(settings: settings, now: now)

        let resetAt = now.addingTimeInterval(300)
        engine.reset(settings: settings, now: resetAt)
        #expect(engine.snapshot.status == .idle)
        #expect(engine.undoState != nil)

        // Undo within 3 seconds succeeds and restores remaining time
        #expect(engine.undoReset(now: resetAt.addingTimeInterval(3)) == true)
        #expect(engine.snapshot.status == .paused)
        #expect(Int(engine.remaining(at: resetAt.addingTimeInterval(3))) == 20 * 60)

        // Reset again and wait 6 seconds -> undo expires
        engine.reset(settings: settings, now: resetAt.addingTimeInterval(10))
        #expect(engine.undoReset(now: resetAt.addingTimeInterval(16)) == false)
    }

    @Test("Focus completion increments daily counter and transitions to short/long rest")
    func focusCompletionTransitions() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let settings = AppSettings(focusMinutes: 25, shortRestMinutes: 5, longRestMinutes: 15, sessionsBeforeLongRest: 2)
        let engine = PomodoroEngine(settings: settings, now: start)

        // Session 1 -> shortRest
        engine.start(settings: settings, now: start)
        let ev1 = engine.evaluateCompletion(settings: settings, now: start.addingTimeInterval(25 * 60 + 1))
        #expect(ev1 == .focusCompleted(nextPhase: .shortRest))
        #expect(engine.snapshot.completedFocusToday == 1)
        #expect(engine.snapshot.phase == .shortRest)

        // Switch back to focus for Session 2 -> longRest
        engine.selectPhase(.focus, settings: settings, now: start.addingTimeInterval(30 * 60))
        engine.start(settings: settings, now: start.addingTimeInterval(30 * 60))
        let ev2 = engine.evaluateCompletion(settings: settings, now: start.addingTimeInterval(55 * 60 + 1))
        #expect(ev2 == .focusCompleted(nextPhase: .longRest))
        #expect(engine.snapshot.completedFocusToday == 2)
        #expect(engine.snapshot.phase == .longRest)
    }
}
