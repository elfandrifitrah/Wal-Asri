import AppKit
import Carbon.HIToolbox
import Foundation
import os
import ShalatCore

/// Central @MainActor coordinator.
/// Event-driven by design: zero repeating timers while idle; 1 Hz UI tick runs ONLY while Focus
/// is actively running and the panel is visible.
@MainActor
final class AppCoordinator {
    enum PanelSurface {
        case pill
        case expanded
        case prayerAlert(ScheduledPrayerAlert)
    }

    private let logger = Logger(subsystem: "com.tristanarkanantapratama.walasri", category: "Coordinator")
    private let store = SettingsStore()
    private let calculator = PrayerCalculator()
    private let alertPlanner = AlertPlanner()
    private let clock: Clock = SystemClock()

    let chimePlayer = ChimePlayer()
    let notificationScheduler = NotificationScheduler()
    let loginItemService = LoginItemService()

    private(set) var settings: AppSettings
    private(set) var schedule: PrayerScheduleWindow?
    let pomodoro: PomodoroEngine

    private var panel: FloatingPanel!
    private var pillView: PillView!
    private var expandedView: ExpandedCardView?
    private var prayerCardView: PrayerTimeCardView?
    private var statusItemController: StatusItemController!

    private var surface: PanelSurface = .pill
    private var pendingOverlap: PrayerOverlapWarning?

    // Event-driven one-shot timers (zero wakeups between events when idle!)
    private var nextAlertTimer: Timer?
    private var nextScheduledAlert: ScheduledPrayerAlert?
    private var focusDeadlineTimer: Timer?
    private var muteExpiryTimer: Timer?
    private var prayerCardAutoDismissTimer: Timer?
    private var undoExpiryTimer: Timer?

    // 1 Hz UI-only tick active ONLY while Focus is running AND panel is visible
    private var focusDisplayTimer: Timer?
    private var isScreenLocked: Bool = false

    // Prevent double-firing alerts across sleep/wake
    private var firedAlertIDs: Set<String> = []
    private var clickOutsideMonitor: Any?

    // Lazy SwiftUI window controllers (allocated on open, released on close to keep idle RAM < 25 MB)
    private var settingsWindow: SettingsWindowController?
    private var onboardingWindow: OnboardingWindowController?
    private var aboutWindow: AboutWindowController?

    // Sandbox-safe global hotkey (Control+Option+P) via Carbon
    nonisolated(unsafe) private var hotKeyRef: EventHotKeyRef?
    private static weak var sharedForHotKey: AppCoordinator?

    init() {
        let loadedSettings = store.loadSettings()
        self.settings = loadedSettings
        let restoredFocus = store.loadFocusSnapshot()
        self.pomodoro = PomodoroEngine(restored: restoredFocus, settings: loadedSettings, now: clock.now)

        setupPanelAndPill()
        self.statusItemController = StatusItemController(coordinator: self)

        observeSystemEvents()
        registerGlobalHotKey()
        recomputeAndReschedule(now: clock.now)
        renderCurrentSurface(now: clock.now)
        updateTimers(now: clock.now)

        if !settings.hasCompletedOnboarding && !CommandLine.arguments.contains("--pill-only") {
            openOnboarding()
        }
    }

    deinit {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
        }
    }

    // MARK: - Panel & Pill Setup

    private func setupPanelAndPill() {
        pillView = PillView(frame: NSRect(x: 0, y: 0, width: 260, height: 40))
        pillView.onExpand = { [weak self] in self?.showExpandedCard() }
        pillView.onToggleFocus = { [weak self] in self?.handleToggleFocusFromPill() }
        pillView.onMuteClick = { [weak self] anchor in self?.showMutePopoverMenu(from: anchor) }
        pillView.onDragFinished = { [weak self] origin in
            self?.store.savePillOrigin(x: origin.x, y: origin.y)
        }
        pillView.contextMenuProvider = { [weak self] in
            guard let self else { return NSMenu() }
            return self.statusItemController.buildContextMenu(
                settings: self.settings,
                focusSnapshot: self.pomodoro.snapshot,
                now: self.clock.now
            )
        }

        panel = FloatingPanel(contentRect: pillView.frame)
        panel.contentView = pillView

        if let saved = store.loadPillOrigin() {
            panel.setFrameOrigin(NSPoint(x: saved.x, y: saved.y))
            panel.clampToVisibleScreen()
        } else {
            panel.placeInDefaultPosition()
        }

        panel.applyPinMode(settings.pinMode)
    }

    // MARK: - System Event Observers

    private func observeSystemEvents() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        wsCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.handleSystemWake() }
        }
        wsCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.stopFocusDisplayTick() }
        }
        wsCenter.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.renderCurrentSurface(now: self.clock.now)
            }
        }

        let nc = NotificationCenter.default
        nc.addObserver(forName: .NSSystemClockDidChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.handleClockOrDayChange() }
        }
        nc.addObserver(forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.handleClockOrDayChange() }
        }
        nc.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.handleClockOrDayChange() }
        }
        nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.panel.clampToVisibleScreen() }
        }
        nc.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: panel, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.syncFocusDisplayTick()
            }
        }

        let dist = DistributedNotificationCenter.default()
        dist.addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.isScreenLocked = true
                self?.stopFocusDisplayTick()
            }
        }
        dist.addObserver(forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.isScreenLocked = false
                self?.handleSystemWake()
            }
        }
    }

    private func handleSystemWake() {
        let now = clock.now
        // Check if an alert fell during sleep (> 2 min late -> silent missed notice, NO chime!)
        if let pending = nextScheduledAlert, pending.fireDate <= now, !firedAlertIDs.contains(pending.id) {
            triggerPrayerAlert(pending, now: now)
        }
        checkFocusCompletion(now: now)
        recomputeAndReschedule(now: now)
        renderCurrentSurface(now: now)
        updateTimers(now: now)
    }

    private func handleClockOrDayChange() {
        let now = clock.now
        firedAlertIDs.removeAll()
        pomodoro.rollDayIfNeeded(now: now)
        recomputeAndReschedule(now: now)
        renderCurrentSurface(now: now)
        updateTimers(now: now)
    }

    // MARK: - Schedule & One-Shot Timers

    func recomputeAndReschedule(now: Date) {
        schedule = calculator.scheduleWindow(for: now, settings: settings)
        notificationScheduler.rescheduleUpcoming(settings: settings, now: now)
        scheduleNextAlertTimer(now: now)
        scheduleMuteExpiryTimer(now: now)
    }

    private func scheduleNextAlertTimer(now: Date) {
        nextAlertTimer?.invalidate()
        nextAlertTimer = nil
        nextScheduledAlert = nil

        let upcoming = alertPlanner.upcomingAlerts(from: now, settings: settings, daysAhead: 2)
        guard let next = upcoming.first(where: { !firedAlertIDs.contains($0.id) }) else { return }

        nextScheduledAlert = next
        let delay = max(0.5, next.fireDate.timeIntervalSince(now))
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.triggerPrayerAlert(next, now: self.clock.now)
                self.recomputeAndReschedule(now: self.clock.now)
                self.renderCurrentSurface(now: self.clock.now)
            }
        }
        timer.tolerance = 1.0
        RunLoop.main.add(timer, forMode: .common)
        nextAlertTimer = timer
    }

    private func scheduleMuteExpiryTimer(now: Date) {
        muteExpiryTimer?.invalidate()
        muteExpiryTimer = nil
        guard !settings.muteIndefinitely, let until = settings.muteUntil else { return }
        if until <= now {
            settings.muteUntil = nil
            store.saveSettings(settings)
            return
        }
        let timer = Timer(timeInterval: until.timeIntervalSince(now) + 0.5, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.settings.muteUntil = nil
                self.store.saveSettings(self.settings)
                self.notificationScheduler.rescheduleUpcoming(settings: self.settings, now: self.clock.now)
                self.renderCurrentSurface(now: self.clock.now)
            }
        }
        timer.tolerance = 2.0
        RunLoop.main.add(timer, forMode: .common)
        muteExpiryTimer = timer
    }

    private func updateTimers(now: Date) {
        focusDeadlineTimer?.invalidate()
        focusDeadlineTimer = nil

        if pomodoro.snapshot.status == .running, let end = pomodoro.snapshot.endDate {
            let delay = max(0.1, end.timeIntervalSince(now))
            let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.checkFocusCompletion(now: self.clock.now)
                }
            }
            timer.tolerance = 0.2
            RunLoop.main.add(timer, forMode: .common)
            focusDeadlineTimer = timer
        }

        syncFocusDisplayTick()
    }

    /// 1 Hz UI tick runs ONLY when Focus is running AND panel is visible & unlocked.
    private func syncFocusDisplayTick() {
        let isRunning = (pomodoro.snapshot.status == .running)
        let isPanelVisible = (settings.pinMode != .hiddenToMenuBar) && panel.occlusionState.contains(.visible)
        let shouldTick = isRunning && !isScreenLocked && (isPanelVisible || true)
        // Note: Menu bar also shows mm:ss during Focus; pause completely when screen is locked or not running.
        if shouldTick && isRunning && !isScreenLocked {
            if focusDisplayTimer == nil {
                let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        self?.tickFocusDisplay()
                    }
                }
                timer.tolerance = 0.2
                RunLoop.main.add(timer, forMode: .common)
                focusDisplayTimer = timer
            }
        } else {
            stopFocusDisplayTick()
        }
    }

    private func stopFocusDisplayTick() {
        focusDisplayTimer?.invalidate()
        focusDisplayTimer = nil
    }

    private func tickFocusDisplay() {
        let now = clock.now
        if pomodoro.snapshot.status == .running,
           let end = pomodoro.snapshot.endDate,
           now >= end {
            checkFocusCompletion(now: now)
            return
        }

        let rem = pomodoro.remaining(at: now)
        let progress = pomodoro.progress(at: now)
        let label = formattedPillFocusLabel(now: now)

        if panel.occlusionState.contains(.visible) {
            switch surface {
            case .pill:
                pillView.updateFocusTick(label: label, progress: progress)
            case .expanded:
                expandedView?.updateFocusTick(engine: pomodoro, now: now)
            case .prayerAlert:
                break
            }
        }

        statusItemController.update(
            nextPrayer: schedule?.nextDisplayPrayer(after: now, settings: settings),
            focusSnapshot: pomodoro.snapshot,
            focusRemaining: rem,
            settings: settings,
            now: now
        )
    }

    // MARK: - Prayer Alert Delivery

    private func triggerPrayerAlert(_ alert: ScheduledPrayerAlert, now: Date) {
        guard !firedAlertIDs.contains(alert.id) else { return }
        firedAlertIDs.insert(alert.id)

        let delivery = alertPlanner.deliveryMode(for: alert, now: now, settings: settings)
        switch delivery {
        case .missedSilent:
            notificationScheduler.deliverSilentMissed(alert: alert, settings: settings)
            return
        case .active(let playSound):
            if alert.alertKind == .onTime && alert.prayerKind.isFardhu && settings.smartShalatGuardEnabled {
                if pomodoro.pauseForPrayer(alert.prayerKind, now: now) {
                    persistFocus()
                    updateTimers(now: now)
                }
            }
            if playSound {
                chimePlayer.play()
            }
            if settings.pinMode != .hiddenToMenuBar {
                showPrayerAlertCard(alert: alert)
            }
        }
    }

    // MARK: - Surface Management (Pill / Expanded / Prayer-Time Card)

    private func renderCurrentSurface(now: Date) {
        let nextDisplay = schedule?.nextDisplayPrayer(after: now, settings: settings)
        let rem = pomodoro.remaining(at: now)

        statusItemController.update(
            nextPrayer: nextDisplay,
            focusSnapshot: pomodoro.snapshot,
            focusRemaining: rem,
            settings: settings,
            now: now
        )

        switch surface {
        case .pill:
            let state = makePillState(nextPrayer: nextDisplay, now: now)
            let ideal = pillView.update(state: state)
            panel.allowsKeyboardFocus = false
            if panel.contentView !== pillView {
                panel.contentView = pillView
            }
            panel.resizeKeepingAnchor(to: ideal)
        case .expanded:
            rebuildExpandedCard(now: now)
        case .prayerAlert(let alert):
            showPrayerAlertCard(alert: alert)
        }
    }

    private func makePillState(nextPrayer: PrayerEntry?, now: Date) -> PillRenderState {
        let kind = nextPrayer?.kind ?? .fajr
        let name = nextPrayer.map { L10n.prayerName($0.kind, isJumuah: $0.isJumuah) } ?? L10n.prayerName(.fajr)
        let clockStr = nextPrayer.map {
            L10n.formatClock($0.time, timeZone: settings.location.timeZone, preference: settings.timeFormat)
        } ?? "--:--"

        return PillRenderState(
            prayerKind: kind,
            prayerName: name,
            prayerClock: clockStr,
            focusPhase: pomodoro.snapshot.phase,
            focusStatus: pomodoro.snapshot.status,
            focusLabel: formattedPillFocusLabel(now: now),
            focusProgress: pomodoro.progress(at: now),
            isMuted: settings.isMuted(at: now),
            pillSize: settings.pillSize,
            solidBackground: settings.solidBackground,
            opacity: settings.pillOpacity
        )
    }

    private func formattedPillFocusLabel(now: Date) -> String {
        switch pomodoro.snapshot.status {
        case .idle:
            switch pomodoro.snapshot.phase {
            case .focus:     return L10n.tr("pill.focus")
            case .shortRest: return L10n.tr("pill.rest")
            case .longRest:  return L10n.tr("pill.long_rest")
            }
        case .running, .paused, .pausedForPrayer:
            let time = L10n.formatDurationMMSS(pomodoro.remaining(at: now))
            if pomodoro.snapshot.phase == .focus {
                return time
            } else {
                return "\(L10n.tr("pill.rest")) \(time)"
            }
        }
    }

    func showPill() {
        removeClickOutsideMonitor()
        prayerCardAutoDismissTimer?.invalidate()
        prayerCardAutoDismissTimer = nil
        expandedView = nil
        prayerCardView = nil
        pendingOverlap = nil
        surface = .pill
        renderCurrentSurface(now: clock.now)
    }

    func showExpandedCard() {
        prayerCardAutoDismissTimer?.invalidate()
        prayerCardView = nil
        surface = .expanded
        rebuildExpandedCard(now: clock.now)
        installClickOutsideMonitor()
    }

    private func rebuildExpandedCard(now: Date) {
        let card = ExpandedCardView(
            schedule: schedule,
            settings: settings,
            engine: pomodoro,
            overlap: pendingOverlap,
            now: now
        )
        card.onClose = { [weak self] in self?.showPill() }
        card.onOpenSettings = { [weak self] in
            self?.showPill()
            self?.openSettings()
        }
        card.onOpenAbout = { [weak self] in
            self?.showPill()
            self?.openAbout()
        }
        card.onQuit = {
            NSApp.terminate(nil)
        }
        card.onToggleFocus = { [weak self] in self?.handleToggleFocusFromCard() }
        card.onResetOrUndo = { [weak self] in self?.handleResetOrUndo() }
        card.onSelectPreset = { [weak self] preset in self?.selectFocusPreset(preset) }
        card.onTaskChanged = { [weak self] text in
            guard let self else { return }
            self.pomodoro.setTaskLabel(text)
            self.persistFocus()
        }
        card.onTrimOverlap = { [weak self] warning in
            guard let self else { return }
            self.pendingOverlap = nil
            self.pomodoro.start(settings: self.settings, now: self.clock.now, overrideDuration: warning.trimmedDuration)
            self.persistFocus()
            self.updateTimers(now: self.clock.now)
            self.renderCurrentSurface(now: self.clock.now)
        }
        card.onIgnoreOverlap = { [weak self] in
            guard let self else { return }
            self.pendingOverlap = nil
            self.pomodoro.start(settings: self.settings, now: self.clock.now)
            self.persistFocus()
            self.updateTimers(now: self.clock.now)
            self.renderCurrentSurface(now: self.clock.now)
        }
        card.onUnmute = { [weak self] in self?.unmute() }
        card.onTextEditingChanged = { [weak self] editing in
            guard let self else { return }
            self.panel.allowsKeyboardFocus = editing
            if editing {
                self.panel.makeKey()
            }
        }
        card.onDragFinished = { [weak self] _ in
            guard let self else { return }
            // Persist top-left anchor converted back to collapsed pill origin so relaunch stays aligned.
            let pillY = self.panel.frame.maxY - self.pillView.frame.height
            self.store.savePillOrigin(x: self.panel.frame.minX, y: pillY)
        }

        let targetSize = card.frame.size
        expandedView = card
        panel.contentView = card
        panel.allowsKeyboardFocus = true
        panel.resizeKeepingAnchor(to: targetSize)
        panel.makeKeyAndOrderFront(nil)
    }

    private func showPrayerAlertCard(alert: ScheduledPrayerAlert) {
        removeClickOutsideMonitor()
        expandedView = nil
        surface = .prayerAlert(alert)

        let name = L10n.prayerName(alert.prayerKind, isJumuah: alert.isJumuah)
        let clockText = L10n.formatClock(alert.prayerTime, timeZone: settings.location.timeZone, preference: settings.timeFormat)
        let isPre = (alert.alertKind == .preReminder)
        let title = isPre ? L10n.tr("alert.pre_reminder", name, alert.leadMinutes) : L10n.tr("alert.time_for", name)
        let subtitle = isPre ? "\(name) · \(clockText)" : clockText

        let card = PrayerTimeCardView(
            kind: alert.prayerKind,
            title: title,
            subtitle: subtitle,
            isPreReminder: isPre,
            solidBackground: settings.solidBackground,
            opacity: settings.pillOpacity
        )
        card.onGoingToPray = { [weak self] in
            guard let self else { return }
            self.chimePlayer.stop()
            self.pomodoro.pauseForPrayer(alert.prayerKind, now: self.clock.now)
            self.persistFocus()
            self.updateTimers(now: self.clock.now)
            self.showPill()
        }
        card.onDismiss = { [weak self] in
            self?.chimePlayer.stop()
            self?.showPill()
        }
        card.onDragFinished = { [weak self] _ in
            guard let self else { return }
            let pillY = self.panel.frame.maxY - self.pillView.frame.height
            self.store.savePillOrigin(x: self.panel.frame.minX, y: pillY)
        }

        let targetSize = card.preferredSize
        prayerCardView = card
        panel.allowsKeyboardFocus = false
        panel.contentView = card
        panel.resizeKeepingAnchor(to: targetSize)
        panel.orderFrontRegardless()

        // Auto-shrink back to the pill after 5 minutes (1 minute for pre-reminder)
        prayerCardAutoDismissTimer?.invalidate()
        let dismissDelay: TimeInterval = isPre ? 60 : 300
        let timer = Timer(timeInterval: dismissDelay, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if case .prayerAlert = self.surface {
                    self.showPill()
                }
            }
        }
        timer.tolerance = 2.0
        RunLoop.main.add(timer, forMode: .common)
        prayerCardAutoDismissTimer = timer
    }

    func previewPrayerAlert() {
        let now = clock.now
        let next = schedule?.nextFardhu(after: now) ?? PrayerEntry(kind: .maghrib, time: now)
        let sample = ScheduledPrayerAlert(
            prayerKind: next.kind,
            alertKind: .onTime,
            fireDate: now,
            prayerTime: next.time,
            isJumuah: next.isJumuah,
            leadMinutes: 0
        )
        if settings.alertStyle == .chime {
            chimePlayer.play()
        }
        ensurePillVisible()
        showPrayerAlertCard(alert: sample)
    }

    private func installClickOutsideMonitor() {
        removeClickOutsideMonitor()
        clickOutsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if case .expanded = self.surface {
                    let loc = NSEvent.mouseLocation
                    if !self.panel.frame.contains(loc) {
                        self.showPill()
                    }
                }
            }
        }
    }

    private func removeClickOutsideMonitor() {
        if let monitor = clickOutsideMonitor {
            NSEvent.removeMonitor(monitor)
            clickOutsideMonitor = nil
        }
    }

    // MARK: - Focus Actions

    func handleToggleFocusFromPill() {
        let now = clock.now
        if pomodoro.snapshot.status == .running {
            pomodoro.pause(now: now)
            persistFocus()
            updateTimers(now: now)
            renderCurrentSurface(now: now)
            return
        }

        if let overlap = pomodoro.checkOverlap(
            nextFardhu: schedule?.nextFardhu(after: now),
            settings: settings,
            now: now
        ) {
            pendingOverlap = overlap
            showExpandedCard()
            return
        }

        pomodoro.start(settings: settings, now: now)
        persistFocus()
        updateTimers(now: now)
        renderCurrentSurface(now: now)
    }

    private func handleToggleFocusFromCard() {
        let now = clock.now
        if pomodoro.snapshot.status == .running {
            pomodoro.pause(now: now)
            persistFocus()
            updateTimers(now: now)
            renderCurrentSurface(now: now)
            return
        }

        if let overlap = pomodoro.checkOverlap(
            nextFardhu: schedule?.nextFardhu(after: now),
            settings: settings,
            now: now
        ) {
            pendingOverlap = overlap
            renderCurrentSurface(now: now)
            return
        }

        pendingOverlap = nil
        pomodoro.start(settings: settings, now: now)
        persistFocus()
        updateTimers(now: now)
        renderCurrentSurface(now: now)
    }

    private func handleResetOrUndo() {
        let now = clock.now
        if pomodoro.undoReset(now: now) {
            undoExpiryTimer?.invalidate()
            undoExpiryTimer = nil
        } else {
            pomodoro.reset(settings: settings, now: now)
            // Schedule UI refresh when 5-second Undo expires
            undoExpiryTimer?.invalidate()
            let t = Timer(timeInterval: 5.2, repeats: false) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if case .expanded = self.surface {
                        self.renderCurrentSurface(now: self.clock.now)
                    }
                }
            }
            RunLoop.main.add(t, forMode: .common)
            undoExpiryTimer = t
        }
        pendingOverlap = nil
        persistFocus()
        updateTimers(now: now)
        renderCurrentSurface(now: now)
    }

    private func selectFocusPreset(_ preset: FocusPreset) {
        if preset == .custom {
            showPill()
            openSettings()
            return
        }
        settings.applyFocusPreset(preset)
        store.saveSettings(settings)
        pomodoro.syncDurationsWithSettings(settings)
        persistFocus()
        renderCurrentSurface(now: clock.now)
    }

    private func checkFocusCompletion(now: Date) {
        guard let event = pomodoro.evaluateCompletion(settings: settings, now: now) else { return }
        persistFocus()
        updateTimers(now: now)
        let shouldPlay = !settings.isMuted(at: now) && (settings.alertStyle == .chime)
        if shouldPlay {
            chimePlayer.play()
        }
        notificationScheduler.deliverFocusCompletion(event: event, settings: settings, playSound: shouldPlay)
        renderCurrentSurface(now: now)
    }

    private func persistFocus() {
        store.saveFocusSnapshot(pomodoro.snapshot)
    }

    // MARK: - Mute & Settings Updates

    private func showMutePopoverMenu(from anchor: NSView) {
        let now = clock.now
        let menu = NSMenu()
        if settings.isMuted(at: now) {
            let item = NSMenuItem(title: L10n.tr("menu.unmute"), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
            item.target = self
            item.action = #selector(menuActionUnmute)
            menu.addItem(item)
        } else {
            let m1 = NSMenuItem(title: L10n.tr("menu.mute_1h"), action: #selector(menuActionMute1h), keyEquivalent: "")
            m1.target = self
            menu.addItem(m1)
            let m2 = NSMenuItem(title: L10n.tr("menu.mute_next"), action: #selector(menuActionMuteNext), keyEquivalent: "")
            m2.target = self
            menu.addItem(m2)
            let m3 = NSMenuItem(title: L10n.tr("menu.mute_forever"), action: #selector(menuActionMuteForever), keyEquivalent: "")
            m3.target = self
            menu.addItem(m3)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: anchor.bounds.height + 4), in: anchor)
    }

    @objc private func menuActionMute1h() { muteForOneHour() }
    @objc private func menuActionMuteNext() { muteUntilNextPrayer() }
    @objc private func menuActionMuteForever() { muteIndefinitely() }
    @objc private func menuActionUnmute() { unmute() }

    func muteForOneHour() {
        settings.muteIndefinitely = false
        settings.muteUntil = clock.now.addingTimeInterval(3600)
        applySettings(settings)
    }

    func muteUntilNextPrayer() {
        settings.muteIndefinitely = false
        if let next = schedule?.nextFardhu(after: clock.now) {
            settings.muteUntil = next.time.addingTimeInterval(60)
        } else {
            settings.muteUntil = clock.now.addingTimeInterval(3600)
        }
        applySettings(settings)
    }

    func muteIndefinitely() {
        settings.muteIndefinitely = true
        settings.muteUntil = nil
        applySettings(settings)
    }

    func unmute() {
        settings.muteIndefinitely = false
        settings.muteUntil = nil
        applySettings(settings)
    }

    func setPinMode(_ mode: WindowPinMode) {
        settings.pinMode = mode
        store.saveSettings(settings)
        panel.applyPinMode(mode)
        if mode != .hiddenToMenuBar {
            panel.clampToVisibleScreen()
        }
        renderCurrentSurface(now: clock.now)
        syncFocusDisplayTick()
    }

    func togglePillVisibility() {
        if settings.pinMode == .hiddenToMenuBar {
            setPinMode(.alwaysOnTop)
        } else {
            showPill()
            setPinMode(.hiddenToMenuBar)
        }
    }

    func setPillSize(_ size: PillSize) {
        settings.pillSize = size
        store.saveSettings(settings)
        renderCurrentSurface(now: clock.now)
    }

    func applyDockIconVisibility() {
        let target: NSApplication.ActivationPolicy = settings.showDockIcon ? .regular : .accessory
        if NSApp.activationPolicy() != target {
            NSApp.setActivationPolicy(target)
        }
    }

    func ensurePillVisible() {
        if settings.pinMode == .hiddenToMenuBar {
            setPinMode(.alwaysOnTop)
        } else {
            panel.orderFrontRegardless()
            panel.clampToVisibleScreen()
        }
    }

    func applySettings(_ updated: AppSettings) {
        let valid = updated.validated()
        let prevLogin = settings.launchAtLogin
        let prevPin = settings.pinMode
        let prevDock = settings.showDockIcon
        settings = valid
        store.saveSettings(valid)

        if valid.launchAtLogin != prevLogin {
            _ = loginItemService.setEnabled(valid.launchAtLogin)
        }
        if valid.pinMode != prevPin {
            panel.applyPinMode(valid.pinMode)
        }
        if valid.showDockIcon != prevDock {
            applyDockIconVisibility()
        }

        pomodoro.syncDurationsWithSettings(valid)
        recomputeAndReschedule(now: clock.now)
        renderCurrentSurface(now: clock.now)
        updateTimers(now: clock.now)
    }

    // MARK: - Lazy SwiftUI Windows (allocated on open, released on close!)

    func openSettings() {
        if let existing = settingsWindow {
            existing.window?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let wc = SettingsWindowController(coordinator: self) { [weak self] in
            self?.settingsWindow = nil
        }
        settingsWindow = wc
        wc.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func openOnboarding() {
        if let existing = onboardingWindow {
            existing.window?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let wc = OnboardingWindowController(coordinator: self) { [weak self] in
            self?.onboardingWindow = nil
        }
        onboardingWindow = wc
        wc.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func openAbout() {
        if let existing = aboutWindow {
            existing.window?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let wc = AboutWindowController { [weak self] in
            self?.aboutWindow = nil
        }
        aboutWindow = wc
        wc.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Sandbox-Safe Global Hotkey (Control + Option + P)

    private func registerGlobalHotKey() {
        AppCoordinator.sharedForHotKey = self
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, _ -> OSStatus in
                Task { @MainActor in
                    AppCoordinator.sharedForHotKey?.togglePillVisibility()
                }
                return noErr
            },
            1,
            &eventType,
            nil,
            nil
        )
        let hotKeyID = EventHotKeyID(signature: OSType(0x50464F43), id: 1) // 'PFOC'
        RegisterEventHotKey(
            UInt32(kVK_ANSI_P),
            UInt32(controlKey | optionKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
    }
}
