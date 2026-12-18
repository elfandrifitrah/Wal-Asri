import AppKit
import ShalatCore

/// Expanded floating card (plain AppKit, built on demand when opened and freed on close).
/// Strictly shows Today's Shalat schedule + Focus/Rest controls + optional overlap prompt.
@MainActor
final class ExpandedCardView: NSView, NSTextFieldDelegate {
    var onClose: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onOpenAbout: (() -> Void)?
    var onQuit: (() -> Void)?
    var onToggleFocus: (() -> Void)?
    var onResetOrUndo: (() -> Void)?
    var onSelectPreset: ((FocusPreset) -> Void)?
    var onTaskChanged: ((String) -> Void)?
    var onTrimOverlap: ((PrayerOverlapWarning) -> Void)?
    var onIgnoreOverlap: (() -> Void)?
    var onUnmute: (() -> Void)?
    var onTextEditingChanged: ((Bool) -> Void)?
    var onDragFinished: ((NSPoint) -> Void)?

    private let visualEffect = NSVisualEffectView()
    private let tintLayer = CALayer()
    private let borderLayer = CAShapeLayer()
    private let dragHandle = NSView()
    private let stack = NSStackView()
    private let collapseButton = NSButton()

    // Live-updated Focus widgets so 1 Hz updates touch only 2 elements
    private let ringView = FocusRingView()
    private let timeLabel = NSTextField(labelWithString: "25:00")
    private let phaseLabel = NSTextField(labelWithString: "")
    private let primaryButton = NSButton()
    private let secondaryButton = NSButton()
    private let taskField = NSTextField()

    private var solidBackground: Bool = false
    private var activeOverlap: PrayerOverlapWarning?
    private var dragStartScreenPoint: NSPoint?
    private var dragStartWindowOrigin: NSPoint?
    private var didDrag: Bool = false

    init(
        schedule: PrayerScheduleWindow?,
        settings: AppSettings,
        engine: PomodoroEngine,
        overlap: PrayerOverlapWarning?,
        now: Date
    ) {
        self.solidBackground = settings.solidBackground
        self.activeOverlap = overlap
        super.init(frame: NSRect(x: 0, y: 0, width: 348, height: 480))
        wantsLayer = true
        build(schedule: schedule, settings: settings, engine: engine, overlap: overlap, now: now)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func build(
        schedule: PrayerScheduleWindow?,
        settings: AppSettings,
        engine: PomodoroEngine,
        overlap: PrayerOverlapWarning?,
        now: Date
    ) {
        let radius: CGFloat = 16
        visualEffect.material = .hudWindow
        visualEffect.blendingMode = .behindWindow
        visualEffect.state = settings.solidBackground ? .inactive : .active
        visualEffect.alphaValue = CGFloat(settings.pillOpacity)
        visualEffect.wantsLayer = true
        visualEffect.layer?.cornerRadius = radius
        visualEffect.layer?.masksToBounds = true
        addSubview(visualEffect)

        tintLayer.cornerRadius = radius
        visualEffect.layer?.addSublayer(tintLayer)

        borderLayer.fillColor = NSColor.clear.cgColor
        borderLayer.lineWidth = 1.0
        layer?.addSublayer(borderLayer)

        dragHandle.wantsLayer = true
        dragHandle.layer?.cornerRadius = 2.0
        dragHandle.translatesAutoresizingMaskIntoConstraints = false
        addSubview(dragHandle)

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        collapseButton.bezelStyle = .regularSquare
        collapseButton.isBordered = false
        collapseButton.imagePosition = .imageOnly
        collapseButton.image = Theme.symbolImage("chevron.compact.up", pointSize: 15, weight: .semibold)
        collapseButton.contentTintColor = .secondaryLabelColor
        collapseButton.toolTip = L10n.tr("a11y.collapse")
        collapseButton.setAccessibilityLabel(L10n.tr("a11y.collapse"))
        collapseButton.target = self
        collapseButton.action = #selector(handleClose)
        collapseButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(collapseButton)

        NSLayoutConstraint.activate([
            dragHandle.topAnchor.constraint(equalTo: topAnchor, constant: 7),
            dragHandle.centerXAnchor.constraint(equalTo: centerXAnchor),
            dragHandle.widthAnchor.constraint(equalToConstant: 36),
            dragHandle.heightAnchor.constraint(equalToConstant: 4),

            stack.topAnchor.constraint(equalTo: topAnchor, constant: 18),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: collapseButton.topAnchor, constant: -4),

            collapseButton.centerXAnchor.constraint(equalTo: centerXAnchor),
            collapseButton.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
            collapseButton.widthAnchor.constraint(equalToConstant: 96),
            collapseButton.heightAnchor.constraint(equalToConstant: 22)
        ])

        // 1. Header: Today · Date + City button
        stack.addArrangedSubview(makeHeader(settings: settings, now: now))

        // City timezone note if different from Mac's system timezone
        if settings.location.timeZone.secondsFromGMT(for: now) != TimeZone.current.secondsFromGMT(for: now) {
            let tzNote = NSTextField(labelWithString: L10n.tr("pill.city_tz_note", settings.location.cityName))
            tzNote.font = Theme.roundedFont(size: 11, weight: .medium)
            tzNote.textColor = .secondaryLabelColor
            stack.addArrangedSubview(tzNote)
        }

        // Muted banner if currently muted
        if settings.isMuted(at: now) {
            stack.addArrangedSubview(makeMutedBanner(settings: settings, now: now))
        }

        stack.addArrangedSubview(makeDivider())

        // 2. Schedule rows
        if let schedule {
            let nextEntry = schedule.nextTrackedEntry(after: now, settings: settings)
            let tracked = schedule.today.trackedEntries(using: settings)
            for entry in tracked {
                let isNext = (entry == nextEntry)
                let isPast = (entry.time <= now)
                stack.addArrangedSubview(
                    makePrayerRow(entry: entry, isNext: isNext, isPast: isPast, settings: settings, now: now)
                )
            }
        }

        stack.addArrangedSubview(makeDivider())

        // 3. Focus Section
        if let overlap {
            stack.addArrangedSubview(makeOverlapBanner(overlap: overlap, settings: settings))
        } else if engine.snapshot.status == .pausedForPrayer {
            stack.addArrangedSubview(makeWelcomeBackBanner())
        }

        stack.addArrangedSubview(makeFocusBlock(settings: settings, engine: engine, now: now))
        stack.addArrangedSubview(makePresetAndCountRow(settings: settings, engine: engine))

        stack.addArrangedSubview(makeDivider())

        // 4. Footer: Settings + Close
        stack.addArrangedSubview(makeFooter())

        // Compute ideal height cleanly from Auto Layout
        layoutSubtreeIfNeeded()
        let fitting = stack.fittingSize
        let totalHeight = ceil(fitting.height) + 48
        frame.size = NSSize(width: 348, height: totalHeight)
        updateLayers()
    }

    func updateFocusTick(engine: PomodoroEngine, now: Date) {
        let rem = engine.remaining(at: now)
        timeLabel.stringValue = L10n.formatDurationMMSS(rem)
        ringView.progress = engine.progress(at: now)
    }

    private func makeHeader(settings: AppSettings, now: Date) -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .centerY
        row.translatesAutoresizingMaskIntoConstraints = false
        row.widthAnchor.constraint(equalToConstant: 316).isActive = true

        let df = DateFormatter()
        df.timeZone = settings.location.timeZone
        df.dateFormat = "EEEE, d MMM"
        let dateText = "\(L10n.tr("pill.today")) · \(df.string(from: now))"

        let title = NSTextField(labelWithString: dateText)
        title.font = Theme.roundedFont(size: 13, weight: .semibold)
        title.textColor = .labelColor
        row.addArrangedSubview(title)

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        row.addArrangedSubview(spacer)

        let cityBtn = NSButton(title: "\(settings.location.cityName) ⌄", target: self, action: #selector(handleSettings))
        cityBtn.isBordered = false
        cityBtn.font = Theme.roundedFont(size: 12, weight: .semibold)
        cityBtn.contentTintColor = .secondaryLabelColor
        row.addArrangedSubview(cityBtn)

        return row
    }

    private func makeMutedBanner(settings: AppSettings, now: Date) -> NSView {
        let box = NSView()
        box.wantsLayer = true
        box.layer?.cornerRadius = 10
        box.layer?.backgroundColor = NSColor.systemOrange.withAlphaComponent(0.16).cgColor
        box.translatesAutoresizingMaskIntoConstraints = false
        box.widthAnchor.constraint(equalToConstant: 316).isActive = true
        box.heightAnchor.constraint(equalToConstant: 32).isActive = true

        let msg: String
        if settings.muteIndefinitely {
            msg = L10n.tr("pill.muted_indefinitely")
        } else if let until = settings.muteUntil {
            let clock = L10n.formatClock(until, timeZone: .current, preference: settings.timeFormat)
            msg = L10n.tr("pill.muted_until", clock)
        } else {
            msg = L10n.tr("pill.muted_indefinitely")
        }

        let label = NSTextField(labelWithString: msg)
        label.font = Theme.roundedFont(size: 12, weight: .medium)
        label.textColor = .labelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(label)

        let unmuteBtn = NSButton(title: L10n.tr("pill.unmute"), target: self, action: #selector(handleUnmute))
        unmuteBtn.isBordered = false
        unmuteBtn.font = Theme.roundedFont(size: 12, weight: .bold)
        unmuteBtn.contentTintColor = .systemOrange
        unmuteBtn.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(unmuteBtn)

        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 10),
            label.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            unmuteBtn.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -10),
            unmuteBtn.centerYAnchor.constraint(equalTo: box.centerYAnchor)
        ])
        return box
    }

    private func makePrayerRow(
        entry: PrayerEntry,
        isNext: Bool,
        isPast: Bool,
        settings: AppSettings,
        now: Date
    ) -> NSView {
        let row = NSView()
        row.wantsLayer = true
        row.layer?.cornerRadius = 10
        row.translatesAutoresizingMaskIntoConstraints = false
        row.widthAnchor.constraint(equalToConstant: 316).isActive = true
        row.heightAnchor.constraint(equalToConstant: isNext ? 34 : 28).isActive = true

        let accent = Theme.prayerColor(for: entry.kind)
        if isNext {
            row.layer?.backgroundColor = accent.withAlphaComponent(0.16).cgColor
        }

        let icon = NSImageView()
        icon.image = Theme.symbolImage(entry.kind.sfSymbolName, pointSize: 14, weight: .semibold)
        icon.contentTintColor = accent
        icon.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(icon)

        let name = NSTextField(labelWithString: L10n.prayerName(entry.kind, isJumuah: entry.isJumuah))
        name.font = Theme.roundedFont(size: 14, weight: isNext ? .bold : .medium)
        name.textColor = .labelColor
        name.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(name)

        let clockText = L10n.formatClock(entry.time, timeZone: settings.location.timeZone, preference: settings.timeFormat)
        let clock = NSTextField(labelWithString: clockText)
        clock.font = Theme.roundedFont(size: 14, weight: isNext ? .bold : .medium, monospacedDigits: true)
        clock.textColor = isNext ? accent : .labelColor
        clock.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(clock)

        let trailingText: String
        if isNext {
            trailingText = L10n.formatRelativeMinutes(entry.time.timeIntervalSince(now))
        } else if isPast {
            trailingText = "✓"
        } else {
            trailingText = ""
        }

        let badge = NSTextField(labelWithString: trailingText)
        badge.font = Theme.roundedFont(size: 12, weight: .semibold)
        badge.textColor = isNext ? accent : accent.withAlphaComponent(0.75)
        badge.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(badge)

        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 10),
            icon.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 20),
            icon.heightAnchor.constraint(equalToConstant: 20),

            name.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
            name.centerYAnchor.constraint(equalTo: row.centerYAnchor),

            clock.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 142),
            clock.centerYAnchor.constraint(equalTo: row.centerYAnchor),

            badge.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -10),
            badge.centerYAnchor.constraint(equalTo: row.centerYAnchor)
        ])

        return row
    }

    private func makeOverlapBanner(overlap: PrayerOverlapWarning, settings: AppSettings) -> NSView {
        let box = NSStackView()
        box.orientation = .vertical
        box.alignment = .leading
        box.spacing = 8
        box.edgeInsets = NSEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)
        box.wantsLayer = true
        box.layer?.cornerRadius = 12
        let accent = Theme.prayerColor(for: overlap.prayer.kind)
        box.layer?.backgroundColor = accent.withAlphaComponent(0.14).cgColor
        box.translatesAutoresizingMaskIntoConstraints = false
        box.widthAnchor.constraint(equalToConstant: 316).isActive = true

        let prayerName = L10n.prayerName(overlap.prayer.kind, isJumuah: overlap.prayer.isJumuah)
        let clock = L10n.formatClock(overlap.prayer.time, timeZone: settings.location.timeZone, preference: settings.timeFormat)

        let msg = NSTextField(wrappingLabelWithString: L10n.tr("overlap.message", prayerName, clock, overlap.minutesCutShort))
        msg.font = Theme.roundedFont(size: 13, weight: .medium)
        msg.textColor = .labelColor
        msg.preferredMaxLayoutWidth = 296
        box.addArrangedSubview(msg)

        let btnRow = NSStackView()
        btnRow.orientation = .horizontal
        btnRow.spacing = 8

        let trimBtn = makeCardButton(
            title: L10n.tr("overlap.trim", clock),
            primary: true,
            accent: accent,
            height: 36,
            action: #selector(handleTrimOverlap)
        )
        let keepBtn = makeCardButton(
            title: L10n.tr("overlap.keep", settings.focusMinutes),
            primary: false,
            accent: .labelColor,
            height: 36,
            action: #selector(handleIgnoreOverlap)
        )
        btnRow.addArrangedSubview(trimBtn)
        btnRow.addArrangedSubview(keepBtn)
        box.addArrangedSubview(btnRow)

        return box
    }

    private func makeWelcomeBackBanner() -> NSView {
        let label = NSTextField(labelWithString: L10n.tr("alert.welcome_back"))
        label.font = Theme.roundedFont(size: 13, weight: .semibold)
        label.textColor = Theme.phaseColor(for: .shortRest)
        return label
    }

    private func makeFocusBlock(settings: AppSettings, engine: PomodoroEngine, now: Date) -> NSView {
        let container = NSStackView()
        container.orientation = .vertical
        container.alignment = .leading
        container.spacing = 10
        container.translatesAutoresizingMaskIntoConstraints = false
        container.widthAnchor.constraint(equalToConstant: 316).isActive = true

        // Top row: Ring + mm:ss + phase + optional task input
        let top = NSStackView()
        top.orientation = .horizontal
        top.alignment = .centerY
        top.spacing = 14
        top.translatesAutoresizingMaskIntoConstraints = false
        top.widthAnchor.constraint(equalToConstant: 316).isActive = true

        ringView.lineWidth = 4.5
        ringView.ringColor = Theme.phaseColor(for: engine.snapshot.phase)
        ringView.progress = engine.progress(at: now)
        ringView.translatesAutoresizingMaskIntoConstraints = false
        ringView.widthAnchor.constraint(equalToConstant: 56).isActive = true
        ringView.heightAnchor.constraint(equalToConstant: 56).isActive = true

        timeLabel.stringValue = L10n.formatDurationMMSS(engine.remaining(at: now))
        timeLabel.font = Theme.roundedFont(size: 13, weight: .bold, monospacedDigits: true)
        timeLabel.alignment = .center
        timeLabel.translatesAutoresizingMaskIntoConstraints = false
        ringView.addSubview(timeLabel)
        NSLayoutConstraint.activate([
            timeLabel.centerXAnchor.constraint(equalTo: ringView.centerXAnchor),
            timeLabel.centerYAnchor.constraint(equalTo: ringView.centerYAnchor)
        ])
        top.addArrangedSubview(ringView)

        let rightCol = NSStackView()
        rightCol.orientation = .vertical
        rightCol.alignment = .leading
        rightCol.spacing = 4

        let phaseKey: String = {
            switch engine.snapshot.phase {
            case .focus:     return "pill.focus"
            case .shortRest: return "pill.rest"
            case .longRest:  return "pill.long_rest"
            }
        }()
        phaseLabel.stringValue = L10n.tr(phaseKey)
        phaseLabel.font = Theme.roundedFont(size: 16, weight: .bold)
        phaseLabel.textColor = .labelColor
        rightCol.addArrangedSubview(phaseLabel)

        taskField.placeholderString = L10n.tr("pill.task_placeholder")
        taskField.stringValue = engine.snapshot.taskLabel
        taskField.font = Theme.roundedFont(size: 12, weight: .regular)
        taskField.isBordered = false
        taskField.backgroundColor = .clear
        taskField.focusRingType = .none
        taskField.delegate = self
        taskField.translatesAutoresizingMaskIntoConstraints = false
        taskField.widthAnchor.constraint(equalToConstant: 240).isActive = true
        rightCol.addArrangedSubview(taskField)

        top.addArrangedSubview(rightCol)
        container.addArrangedSubview(top)

        // Big 44pt action buttons row
        let actions = NSStackView()
        actions.orientation = .horizontal
        actions.spacing = 10
        actions.translatesAutoresizingMaskIntoConstraints = false
        actions.widthAnchor.constraint(equalToConstant: 316).isActive = true

        let primaryTitle: String = {
            switch engine.snapshot.status {
            case .running: return L10n.tr("pill.pause")
            case .paused, .pausedForPrayer: return L10n.tr("pill.resume")
            case .idle: return L10n.tr("pill.start")
            }
        }()
        let accent = Theme.phaseColor(for: engine.snapshot.phase)
        configureCardButton(primaryButton, title: primaryTitle, primary: true, accent: accent, height: 44, action: #selector(handleToggleFocus))
        primaryButton.widthAnchor.constraint(equalToConstant: 214).isActive = true

        let canUndo = (engine.undoState != nil && now <= (engine.undoState?.expiresAt ?? .distantPast))
        let secondaryTitle = canUndo ? L10n.tr("pill.undo") : L10n.tr("pill.reset")
        configureCardButton(secondaryButton, title: secondaryTitle, primary: false, accent: .labelColor, height: 44, action: #selector(handleResetOrUndo))
        secondaryButton.widthAnchor.constraint(equalToConstant: 92).isActive = true

        actions.addArrangedSubview(primaryButton)
        actions.addArrangedSubview(secondaryButton)
        container.addArrangedSubview(actions)

        return container
    }

    private func makePresetAndCountRow(settings: AppSettings, engine: PomodoroEngine) -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 6
        row.translatesAutoresizingMaskIntoConstraints = false
        row.widthAnchor.constraint(equalToConstant: 316).isActive = true

        let presets: [(FocusPreset, String)] = [
            (.classic25_5, "25/5"),
            (.deep50_10, "50/10"),
            (.custom, L10n.tr("settings.focus_custom"))
        ]
        for (preset, title) in presets {
            let btn = NSButton(title: title, target: self, action: #selector(handlePresetTap(_:)))
            btn.tag = FocusPreset.allCases.firstIndex(of: preset) ?? 0
            btn.isBordered = false
            btn.wantsLayer = true
            btn.layer?.cornerRadius = 7
            let selected = (settings.focusPreset == preset)
            btn.layer?.backgroundColor = selected ? Theme.phaseColor(for: .focus).withAlphaComponent(0.22).cgColor : Theme.subtleSurface.cgColor
            btn.font = Theme.roundedFont(size: 12, weight: selected ? .bold : .medium)
            btn.contentTintColor = selected ? Theme.phaseColor(for: .focus) : .secondaryLabelColor
            btn.translatesAutoresizingMaskIntoConstraints = false
            btn.heightAnchor.constraint(equalToConstant: 26).isActive = true
            btn.widthAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
            row.addArrangedSubview(btn)
        }

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        row.addArrangedSubview(spacer)

        let doneCount = engine.snapshot.completedFocusToday
        let target = max(1, settings.sessionsBeforeLongRest)
        let filled = min(doneCount % target == 0 && doneCount > 0 ? target : doneCount % target, target)
        let dots = String(repeating: "●", count: filled) + String(repeating: "○", count: max(0, target - filled))
        let countLabel = NSTextField(labelWithString: "\(L10n.tr("pill.sessions_today", doneCount)) \(dots)")
        countLabel.font = Theme.roundedFont(size: 11, weight: .medium)
        countLabel.textColor = .secondaryLabelColor
        row.addArrangedSubview(countLabel)

        return row
    }

    private func makeFooter() -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 12
        row.translatesAutoresizingMaskIntoConstraints = false
        row.widthAnchor.constraint(equalToConstant: 316).isActive = true

        let settingsBtn = NSButton(title: "⚙ \(L10n.tr("pill.settings"))", target: self, action: #selector(handleSettings))
        settingsBtn.isBordered = false
        settingsBtn.font = Theme.roundedFont(size: 13, weight: .medium)
        settingsBtn.contentTintColor = .secondaryLabelColor
        settingsBtn.translatesAutoresizingMaskIntoConstraints = false
        settingsBtn.heightAnchor.constraint(equalToConstant: 28).isActive = true
        row.addArrangedSubview(settingsBtn)

        let aboutBtn = NSButton()
        aboutBtn.bezelStyle = .regularSquare
        aboutBtn.isBordered = false
        aboutBtn.imagePosition = .imageOnly
        aboutBtn.image = Theme.symbolImage("info.circle", pointSize: 13, weight: .medium)
        aboutBtn.contentTintColor = .secondaryLabelColor
        aboutBtn.toolTip = L10n.tr("menu.about")
        aboutBtn.setAccessibilityLabel(L10n.tr("menu.about"))
        aboutBtn.target = self
        aboutBtn.action = #selector(handleAbout)
        aboutBtn.translatesAutoresizingMaskIntoConstraints = false
        aboutBtn.widthAnchor.constraint(equalToConstant: 26).isActive = true
        aboutBtn.heightAnchor.constraint(equalToConstant: 28).isActive = true
        row.addArrangedSubview(aboutBtn)

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        row.addArrangedSubview(spacer)

        let quitBtn = NSButton(title: "⏻ \(L10n.tr("pill.quit"))", target: self, action: #selector(handleQuit))
        quitBtn.isBordered = false
        quitBtn.font = Theme.roundedFont(size: 13, weight: .medium)
        quitBtn.contentTintColor = .systemRed
        quitBtn.translatesAutoresizingMaskIntoConstraints = false
        quitBtn.heightAnchor.constraint(equalToConstant: 28).isActive = true
        row.addArrangedSubview(quitBtn)

        let closeBtn = NSButton(title: "✕ \(L10n.tr("pill.close"))", target: self, action: #selector(handleClose))
        closeBtn.isBordered = false
        closeBtn.font = Theme.roundedFont(size: 13, weight: .medium)
        closeBtn.contentTintColor = .secondaryLabelColor
        closeBtn.translatesAutoresizingMaskIntoConstraints = false
        closeBtn.heightAnchor.constraint(equalToConstant: 28).isActive = true
        row.addArrangedSubview(closeBtn)

        return row
    }

    private func makeDivider() -> NSView {
        let div = NSView()
        div.wantsLayer = true
        div.layer?.backgroundColor = Theme.dividerColor.cgColor
        div.translatesAutoresizingMaskIntoConstraints = false
        div.widthAnchor.constraint(equalToConstant: 316).isActive = true
        div.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return div
    }

    private func makeCardButton(title: String, primary: Bool, accent: NSColor, height: CGFloat, action: Selector) -> NSButton {
        let btn = NSButton()
        configureCardButton(btn, title: title, primary: primary, accent: accent, height: height, action: action)
        return btn
    }

    private func configureCardButton(_ btn: NSButton, title: String, primary: Bool, accent: NSColor, height: CGFloat, action: Selector) {
        btn.title = title
        btn.isBordered = false
        btn.wantsLayer = true
        btn.layer?.cornerRadius = 12
        btn.target = self
        btn.action = action
        btn.translatesAutoresizingMaskIntoConstraints = false
        btn.heightAnchor.constraint(equalToConstant: height).isActive = true

        let fg: NSColor = primary ? .white : .labelColor
        btn.layer?.backgroundColor = primary ? accent.cgColor : Theme.subtleSurface.cgColor
        btn.attributedTitle = NSAttributedString(
            string: title,
            attributes: [.foregroundColor: fg, .font: Theme.roundedFont(size: 14, weight: .semibold)]
        )
    }

    override func layout() {
        super.layout()
        updateLayers()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateLayers()
    }

    private func updateLayers() {
        let radius: CGFloat = 16
        visualEffect.frame = bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tintLayer.frame = bounds
        borderLayer.frame = bounds
        borderLayer.path = CGPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), cornerWidth: radius, cornerHeight: radius, transform: nil)
        CATransaction.commit()

        effectiveAppearance.performAsCurrentDrawingAppearance {
            tintLayer.backgroundColor = Theme.backdropTint(solid: solidBackground).cgColor
            borderLayer.strokeColor = Theme.borderStroke.cgColor
            dragHandle.layer?.backgroundColor = NSColor.secondaryLabelColor.withAlphaComponent(0.45).cgColor
        }
    }

    // MARK: - Drag to Move Anywhere on Expanded Card

    override func mouseDown(with event: NSEvent) {
        dragStartScreenPoint = NSEvent.mouseLocation
        dragStartWindowOrigin = window?.frame.origin
        didDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let startScreen = dragStartScreenPoint,
              let startOrigin = dragStartWindowOrigin,
              let win = window else { return }
        let current = NSEvent.mouseLocation
        let dx = current.x - startScreen.x
        let dy = current.y - startScreen.y
        if !didDrag && hypot(dx, dy) < 4 {
            return
        }
        didDrag = true
        win.setFrameOrigin(NSPoint(x: startOrigin.x + dx, y: startOrigin.y + dy))
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            dragStartScreenPoint = nil
            dragStartWindowOrigin = nil
            didDrag = false
        }
        if didDrag, let panel = window as? FloatingPanel {
            panel.clampToVisibleScreen()
            onDragFinished?(panel.frame.origin)
        }
    }

    // MARK: - Keyboard shortcuts (Esc closes, Space toggles focus when not editing text)

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Esc
            onClose?()
        } else if event.keyCode == 49 { // Space
            onToggleFocus?()
        } else {
            super.keyDown(with: event)
        }
    }

    func controlTextDidBeginEditing(_ obj: Notification) {
        onTextEditingChanged?(true)
    }

    func controlTextDidChange(_ obj: Notification) {
        onTaskChanged?(taskField.stringValue)
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        onTextEditingChanged?(false)
        onTaskChanged?(taskField.stringValue)
    }

    @objc private func handleClose() { onClose?() }
    @objc private func handleSettings() { onOpenSettings?() }
    @objc private func handleAbout() { onOpenAbout?() }
    @objc private func handleQuit() { onQuit?() }
    @objc private func handleToggleFocus() { onToggleFocus?() }
    @objc private func handleResetOrUndo() { onResetOrUndo?() }
    @objc private func handleUnmute() { onUnmute?() }
    @objc private func handleTrimOverlap() {
        if let overlap = activeOverlap {
            onTrimOverlap?(overlap)
        }
    }
    @objc private func handleIgnoreOverlap() { onIgnoreOverlap?() }

    @objc private func handlePresetTap(_ sender: NSButton) {
        let all = FocusPreset.allCases
        if sender.tag >= 0 && sender.tag < all.count {
            onSelectPreset?(all[sender.tag])
        }
    }
}
