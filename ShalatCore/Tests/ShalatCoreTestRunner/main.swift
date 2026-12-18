import Foundation
import ShalatCore

// Zero-dependency test runner so ShalatCore tests execute natively with Command Line Tools
// (even before full Xcode.app is installed).

var passed = 0
var failed = 0

@MainActor
func check(_ condition: Bool, _ message: String, file: String = #file, line: Int = #line) {
    if condition {
        passed += 1
    } else {
        failed += 1
        fputs("FAIL [\(file):\(line)]: \(message)\n", stderr)
    }
}

@MainActor
func runTest(_ name: String, _ block: @MainActor () -> Void) {
    let beforeFail = failed
    block()
    if failed == beforeFail {
        print("PASS: \(name)")
    } else {
        print("FAIL: \(name)")
    }
}

// 1. Jakarta Kemenag RI December schedule
runTest("Jakarta Kemenag RI December schedule is monotonic and matches official bounds") {
    let calc = PrayerCalculator()
    let settings = AppSettings(location: .jakarta, calculationPreset: .kemenagRI, asrSchool: .shafii)
    guard let s = calc.daySchedule(for: DateComponents(year: 2026, month: 12, day: 17), settings: settings) else {
        check(false, "Schedule returned nil")
        return
    }
    check(s.timeZone.identifier == "Asia/Jakarta", "TimeZone should be Asia/Jakarta")
    check(s.isFriday == false, "2026-12-17 is Thursday")

    guard let imsak = s.entry(for: .imsak)?.time,
          let fajr = s.entry(for: .fajr)?.time,
          let sunrise = s.entry(for: .sunrise)?.time,
          let dhuha = s.entry(for: .dhuha)?.time,
          let dhuhr = s.entry(for: .dhuhr)?.time,
          let asr = s.entry(for: .asr)?.time,
          let maghrib = s.entry(for: .maghrib)?.time,
          let isha = s.entry(for: .isha)?.time else {
        check(false, "Missing prayer entries")
        return
    }

    check(imsak < fajr && fajr < sunrise && sunrise < dhuha && dhuha < dhuhr && dhuhr < asr && asr < maghrib && maghrib < isha, "Strict monotonic ordering")
    check(Int(fajr.timeIntervalSince(imsak)) == 600, "Imsak = Fajr - 10m")
    check(Int(dhuha.timeIntervalSince(sunrise)) == 1200, "Dhuha = Sunrise + 20m")

    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = s.timeZone
    check(cal.component(.hour, from: fajr) == 4, "Jakarta Subuh hour is 04")
    check(cal.component(.hour, from: dhuhr) == 11, "Jakarta Dzuhur hour is 11")
    check(cal.component(.hour, from: asr) == 15, "Jakarta Ashar hour is 15")
    check(cal.component(.hour, from: maghrib) == 18, "Jakarta Maghrib hour is 18")
    check(cal.component(.hour, from: isha) == 19, "Jakarta Isya hour is 19")
}

// 2. Friday Jumu'ah detection + lead time
runTest("Friday detects Jumu'ah and applies Jumu'ah pre-reminder lead") {
    let calc = PrayerCalculator()
    let settings = AppSettings(location: .jakarta, preReminderMinutes: 10, jumuahPreReminderMinutes: 35)
    guard let s = calc.daySchedule(for: DateComponents(year: 2026, month: 12, day: 18), settings: settings) else {
        check(false, "Friday schedule nil")
        return
    }
    check(s.isFriday == true, "2026-12-18 is Friday")
    check(s.entry(for: .dhuhr)?.isJumuah == true, "Dhuhr marked as Jumu'ah")

    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "Asia/Jakarta")!
    let fridayMorning = cal.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 1))!
    let alerts = AlertPlanner().upcomingAlerts(from: fridayMorning, settings: settings, daysAhead: 1)
    let pre = alerts.first { $0.prayerKind == .dhuhr && $0.alertKind == .preReminder }
    check(pre?.isJumuah == true && pre?.leadMinutes == 35, "Jumu'ah pre-reminder uses 35 min lead")
}

// 3. High-latitude summer solstice (London)
runTest("High-latitude summer solstice (London) computes valid times") {
    let london = SavedLocation(cityName: "London", countryName: "UK", latitude: 51.51, longitude: -0.13, timeZoneIdentifier: "Europe/London")
    let settings = AppSettings(location: london, calculationPreset: .muslimWorldLeague, highLatitudeRule: .automatic)
    let schedule = PrayerCalculator().daySchedule(for: DateComponents(year: 2026, month: 6, day: 21), settings: settings)
    check(schedule != nil, "London solstice schedule must not be nil")
    if let f = schedule?.entry(for: .fajr)?.time, let i = schedule?.entry(for: .isha)?.time {
        check(f < i, "Fajr < Isha in London summer")
    }
}

// 4. Per-prayer minute offsets
runTest("Per-prayer offsets shift times accurately") {
    let calc = PrayerCalculator()
    let comps = DateComponents(year: 2026, month: 12, day: 17)
    let base = calc.daySchedule(for: comps, settings: AppSettings(location: .jakarta))!
    let shifted = calc.daySchedule(for: comps, settings: AppSettings(location: .jakarta, minuteOffsets: PrayerMinuteOffsets(maghrib: 5)))!
    check(Int(shifted.entry(for: .maghrib)!.time.timeIntervalSince(base.entry(for: .maghrib)!.time)) == 300, "+5 min offset = 300s")
}

// 5. Pomodoro deadline, overlap guard, Fardhu auto-pause, 5-sec reset undo, daily counter
runTest("Pomodoro wall-clock, overlap trim, Fardhu auto-pause, undo, and transitions") {
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    let settings = AppSettings(focusMinutes: 25, shortRestMinutes: 5, longRestMinutes: 15, sessionsBeforeLongRest: 2)
    let engine = PomodoroEngine(settings: settings, now: start)

    let maghrib = PrayerEntry(kind: .maghrib, time: start.addingTimeInterval(12 * 60))
    let warn = engine.checkOverlap(nextFardhu: maghrib, settings: settings, now: start)
    check(warn != nil && Int(warn!.trimmedDuration) == 720 && warn!.minutesCutShort == 13, "Overlap warning & trim")

    engine.start(settings: settings, now: start)
    check(Int(engine.remaining(at: start.addingTimeInterval(600))) == 900, "Wall-clock remaining after 10m = 15m")

    // Non-Fardhu must NOT pause Focus
    check(engine.pauseForPrayer(.sunrise, now: start.addingTimeInterval(60)) == false, "Sunrise does not pause Focus")
    check(engine.pauseForPrayer(.maghrib, now: start.addingTimeInterval(120)) == true, "Maghrib pauses Focus")
    check(engine.snapshot.status == .pausedForPrayer && engine.snapshot.pausedPrayerKind == .maghrib, "Status pausedForPrayer")

    // Reset + 5s Undo
    engine.reset(settings: settings, now: start.addingTimeInterval(130))
    check(engine.snapshot.status == .idle, "Reset sets idle")
    check(engine.undoReset(now: start.addingTimeInterval(133)) == true, "Undo within 5s restores snapshot")
    check(engine.snapshot.status == .pausedForPrayer, "Undo restored pausedForPrayer state")

    // Complete 2 focus sessions -> shortRest then longRest
    engine.selectPhase(.focus, settings: settings, now: start)
    engine.start(settings: settings, now: start)
    let ev1 = engine.evaluateCompletion(settings: settings, now: start.addingTimeInterval(1501))
    check(ev1 == .focusCompleted(nextPhase: .shortRest) && engine.snapshot.completedFocusToday == 1, "1st completion -> shortRest")

    engine.selectPhase(.focus, settings: settings, now: start.addingTimeInterval(1800))
    engine.start(settings: settings, now: start.addingTimeInterval(1800))
    let ev2 = engine.evaluateCompletion(settings: settings, now: start.addingTimeInterval(3301))
    check(ev2 == .focusCompleted(nextPhase: .longRest) && engine.snapshot.completedFocusToday == 2, "2nd completion -> longRest")
}

// 6. Alert planner cap & late-wake suppression
runTest("AlertPlanner caps under 64 notifications and suppresses late-wake audio") {
    let planner = AlertPlanner()
    let settings = AppSettings(location: .jakarta, showImsak: true, showSunrise: true, showDhuha: true, preReminderMinutes: 10)
    let alerts = planner.upcomingAlerts(from: Date(timeIntervalSince1970: 1_797_465_600), settings: settings, daysAhead: 7)
    check(alerts.count == AlertPlanner.maxPendingNotifications && alerts.count < 64, "Notification count capped at 56 < 64")

    let fire = Date(timeIntervalSince1970: 1_700_000_000)
    let sample = ScheduledPrayerAlert(prayerKind: .maghrib, alertKind: .onTime, fireDate: fire, prayerTime: fire, isJumuah: false, leadMinutes: 0)
    check(planner.deliveryMode(for: sample, now: fire.addingTimeInterval(10), settings: AppSettings(alertStyle: .chime)) == .active(playSound: true), "On-time chime plays")
    check(planner.deliveryMode(for: sample, now: fire.addingTimeInterval(180), settings: AppSettings(alertStyle: .chime)) == .missedSilent, "Late >2m is missedSilent")
    check(planner.deliveryMode(for: sample, now: fire.addingTimeInterval(10), settings: AppSettings(alertStyle: .silentGlow)) == .active(playSound: false), "Silent glow has no sound")
}

// 7. Settings clamping, coordinate rounding & corrupt fallback
runTest("Settings clamping, 2-decimal coordinate rounding, and corrupt JSON fallback") {
    let loc = SavedLocation(cityName: "Jakarta", countryName: "ID", latitude: -6.20876, longitude: 106.84559, timeZoneIdentifier: "Asia/Jakarta")
    check(loc.latitude == -6.21 && loc.longitude == 106.85, "Coordinates rounded to 2 decimal places")

    let clamped = AppSettings(minuteOffsets: PrayerMinuteOffsets(fajr: 99, isha: -99), focusMinutes: 0, pillOpacity: 0.05)
    check(clamped.minuteOffsets.fajr == 30 && clamped.minuteOffsets.isha == -30, "Offsets clamped ±30")
    check(clamped.focusMinutes == 1 && clamped.pillOpacity == 0.30, "Focus & opacity clamped")

    let suite = "walasri.selftest.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set(Data("{corrupt".utf8), forKey: "walasri.settings.v1")
    let store = SettingsStore(userDefaults: defaults)
    check(store.loadSettings() == AppSettings(), "Corrupt JSON falls back cleanly to defaults")
}

// 8. Real-time SolarPosition for Bekasi (night, sunrise, noon)
runTest("SolarPosition accurately places Bekasi in night at 21:42 WIB, near sunrise at 05:35 WIB, and day at 12:00 WIB") {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "Asia/Jakarta")!
    let nightDate = cal.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 21, minute: 42))!
    let sunriseDate = cal.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 5, minute: 38))!
    let noonDate = cal.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 12, minute: 0))!

    let nightElev = SolarPosition.solarElevation(latitude: -6.24, longitude: 107.00, at: nightDate)
    let sunriseElev = SolarPosition.solarElevation(latitude: -6.24, longitude: 107.00, at: sunriseDate)
    let noonElev = SolarPosition.solarElevation(latitude: -6.24, longitude: 107.00, at: noonDate)

    check(nightElev < -30.0, "Bekasi at 21:42 WIB must be deep night (got \(nightElev)°)")
    check(abs(sunriseElev) < 5.0, "Bekasi at 05:38 WIB must be near sunrise horizon (got \(sunriseElev)°)")
    check(noonElev > 60.0, "Bekasi at 12:00 WIB must be high midday sun (got \(noonElev)°)")
}

print("\nSummary: \(passed) assertions passed, \(failed) failed.")
exit(failed == 0 ? 0 : 1)
