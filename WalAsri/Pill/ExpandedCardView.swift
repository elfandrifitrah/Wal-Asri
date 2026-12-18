import AppKit
import ShalatCore

/// Expanded floating card matching Waqtu's dark-glass preview aesthetic.
/// Plain AppKit, built on demand when opened and freed on close.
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

    private let cardWidth: CGFloat = 376
    private let contentWidth: CGFloat = 336

    private let visualEffect = NSVisualEffectView()
    private let tintLayer = CALayer()
    private var earthBackdrop: EarthBackdropView?
    private let borderLayer = CAShapeLayer()
    private let dragHandle = NSView()
    private let stack = NSStackView()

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
        super.init(frame: NSRect(x: 0, y: 0, width: 376, height: 480))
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
        let radius: CGFloat = 18
        visualEffect.material = .hudWindow
        visualEffect.blendingMode = .behindWindow
        visualEffect.state = (settings.solidBackground || NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency) ? .inactive : .active
        visualEffect.alphaValue = CGFloat(settings.pillOpacity)
        visualEffect.wantsLayer = true
        visualEffect.layer?.cornerRadius = radius
        visualEffect.layer?.masksToBounds = true
        addSubview(visualEffect)

        tintLayer.cornerRadius = radius
        visualEffect.layer?.addSublayer(tintLayer)

        let earth = EarthBackdropView(location: settings.location, frame: bounds)
        earth.layer?.cornerRadius = radius
        earth.layer?.masksToBounds = true
        earth.alphaValue = CGFloat(settings.pillOpacity)
        addSubview(earth)
        self.earthBackdrop = earth
        // Keep visualEffect hidden while Metal Earth is active so NSVisualEffectView never interferes with CAMetalLayer compositing.
        visualEffect.isHidden = earth.isMetalReady

        borderLayer.fillColor = NSColor.clear.cgColor
        borderLayer.lineWidth = 1.2
        borderLayer.zPosition = 50
        layer?.addSublayer(borderLayer)

        dragHandle.wantsLayer = true
        dragHandle.layer?.cornerRadius = 2.0
        dragHandle.translatesAutoresizingMaskIntoConstraints = false
        addSubview(dragHandle)

        stack.wantsLayer = true
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            dragHandle.topAnchor.constraint(equalTo: topAnchor, constant: 9),
            dragHandle.centerXAnchor.constraint(equalTo: centerXAnchor),
            dragHandle.widthAnchor.constraint(equalToConstant: 36),
            dragHandle.heightAnchor.constraint(equalToConstant: 4),

            stack.topAnchor.constraint(equalTo: topAnchor, constant: 22),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -20),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -14)
        ])

        // 1. Header: Today · Date + City button
        stack.addArrangedSubview(makeHeader(settings: settings, now: now))

        // City timezone note if different from Mac's system timezone
        if settings.location.timeZone.secondsFromGMT(for: now) != TimeZone.current.secondsFromGMT(for: now) {
            let tzNote = NSTextField(labelWithString: L10n.tr("pill.city_tz_note", settings.location.cityName))
            tzNote.font = Theme.roundedFont(size: 11, weight: .medium)
            tzNote.textColor = Theme.secondaryText
            stack.addArrangedSubview(tzNote)
        }

        // Muted banner if currently muted
        if settings.isMuted(at: now) {
            stack.addArrangedSubview(makeMutedBanner(settings: settings, now: now))
        }

        stack.addArrangedSubview(makeDivider())

        // 2. Schedule rows (always vibrant & colorful, even after Isya!)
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

        // 4. Sleek footer matching preview: ⚙ Settings ⓘ    ⌃    ⏻ Quit  ✕ Close
        stack.addArrangedSubview(makeFooter())

        layoutSubtreeIfNeeded()
        let fitting = stack.fittingSize
        let totalHeight = ceil(fitting.height) + 36
        frame.size = NSSize(width: cardWidth, height: totalHeight)
        updateLayers()
        earthBackdrop?.frame = bounds
        earthBackdrop?.needsLayout = true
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
        row.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true

        let df = DateFormatter()
        df.timeZone = settings.location.timeZone
        df.dateFormat = "EEEE, d MMM"
        let dateText = "\(L10n.tr("pill.today")) · \(df.string(from: now))"

        let title = NSTextField(labelWithString: dateText)
        title.font = Theme.roundedFont(size: 13, weight: .bold)
        title.textColor = Theme.primaryText
        row.addArrangedSubview(title)

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        row.addArrangedSubview(spacer)

        let cityBtn = NSButton(title: "\(settings.location.cityName) ⌄", target: self, action: #selector(handleSettings))
        cityBtn.isBordered = false
        cityBtn.attributedTitle = NSAttributedString(
            string: "\(settings.location.cityName) ⌄",
            attributes: [
                .foregroundColor: Theme.secondaryText,
                .font: Theme.roundedFont(size: 12, weight: .semibold)
            ]
        )
        row.addArrangedSubview(cityBtn)

        return row
    }

    private func makeMutedBanner(settings: AppSettings, now: Date) -> NSView {
        let box = NSView()
        box.wantsLayer = true
        box.layer?.cornerRadius = 10
        box.layer?.backgroundColor = Theme.prayerColor(for: .asr).withAlphaComponent(0.18).cgColor
        box.translatesAutoresizingMaskIntoConstraints = false
        box.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true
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
        label.textColor = Theme.primaryText
        label.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(label)

        let unmuteBtn = NSButton(title: L10n.tr("pill.unmute"), target: self, action: #selector(handleUnmute))
        unmuteBtn.isBordered = false
        unmuteBtn.attributedTitle = NSAttributedString(
            string: L10n.tr("pill.unmute"),
            attributes: [
                .foregroundColor: Theme.prayerColor(for: .asr),
                .font: Theme.roundedFont(size: 12, weight: .bold)
            ]
        )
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
        row.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true
        row.heightAnchor.constraint(equalToConstant: isNext ? 34 : 28).isActive = true

        let accent = Theme.prayerColor(for: entry.kind)
        if isNext {
            row.layer?.backgroundColor = accent.withAlphaComponent(0.18).cgColor
        }

        let halo = NSView()
        halo.wantsLayer = true
        halo.layer?.cornerRadius = 11
        halo.layer?.backgroundColor = accent.withAlphaComponent(0.18).cgColor
        halo.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(halo)

        let icon = NSImageView()
        icon.image = Theme.symbolImage(entry.kind.sfSymbolName, pointSize: 13, weight: .semibold)
        icon.contentTintColor = accent
        icon.translatesAutoresizingMaskIntoConstraints = false
        halo.addSubview(icon)

        let name = NSTextField(labelWithString: L10n.prayerName(entry.kind, isJumuah: entry.isJumuah))
        name.font = Theme.roundedFont(size: 14, weight: isNext ? .bold : .medium)
        name.textColor = Theme.primaryText
        name.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(name)

        let clockText = L10n.formatClock(entry.time, timeZone: settings.location.timeZone, preference: settings.timeFormat)
        let clock = NSTextField(labelWithString: clockText)
        clock.font = Theme.roundedFont(size: 14, weight: isNext ? .bold : .medium, monospacedDigits: true)
        clock.textColor = isNext ? accent : Theme.primaryText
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
        badge.font = Theme.roundedFont(size: 12, weight: .bold)
        badge.textColor = isNext ? accent : accent.withAlphaComponent(0.78)
        badge.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(badge)

        NSLayoutConstraint.activate([
            halo.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 8),
            halo.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            halo.widthAnchor.constraint(equalToConstant: 22),
            halo.heightAnchor.constraint(equalToConstant: 22),

            icon.centerXAnchor.constraint(equalTo: halo.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: halo.centerYAnchor),

            name.leadingAnchor.constraint(equalTo: halo.trailingAnchor, constant: 10),
            name.centerYAnchor.constraint(equalTo: row.centerYAnchor),

            clock.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 162),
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
        box.layer?.backgroundColor = accent.withAlphaComponent(0.18).cgColor
        box.translatesAutoresizingMaskIntoConstraints = false
        box.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true

        let prayerName = L10n.prayerName(overlap.prayer.kind, isJumuah: overlap.prayer.isJumuah)
        let clock = L10n.formatClock(overlap.prayer.time, timeZone: settings.location.timeZone, preference: settings.timeFormat)

        let msg = NSTextField(wrappingLabelWithString: L10n.tr("overlap.message", prayerName, clock, overlap.minutesCutShort))
        msg.font = Theme.roundedFont(size: 13, weight: .medium)
        msg.textColor = Theme.primaryText
        msg.preferredMaxLayoutWidth = contentWidth - 20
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
            accent: Theme.primaryText,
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
        container.spacing = 12
        container.translatesAutoresizingMaskIntoConstraints = false
        container.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true

        let top = NSStackView()
        top.orientation = .horizontal
        top.alignment = .centerY
        top.spacing = 14
        top.translatesAutoresizingMaskIntoConstraints = false
        top.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true

        ringView.lineWidth = 4.5
        ringView.ringColor = Theme.phaseColor(for: engine.snapshot.phase)
        ringView.progress = engine.progress(at: now)
        ringView.translatesAutoresizingMaskIntoConstraints = false
        ringView.widthAnchor.constraint(equalToConstant: 56).isActive = true
        ringView.heightAnchor.constraint(equalToConstant: 56).isActive = true

        timeLabel.stringValue = L10n.formatDurationMMSS(engine.remaining(at: now))
        timeLabel.font = Theme.roundedFont(size: 13, weight: .bold, monospacedDigits: true)
        timeLabel.textColor = Theme.primaryText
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
        phaseLabel.textColor = Theme.primaryText
        rightCol.addArrangedSubview(phaseLabel)

        taskField.placeholderAttributedString = NSAttributedString(
            string: L10n.tr("pill.task_placeholder"),
            attributes: [.foregroundColor: Theme.secondaryText, .font: Theme.roundedFont(size: 12, weight: .regular)]
        )
        taskField.stringValue = engine.snapshot.taskLabel
        taskField.font = Theme.roundedFont(size: 12, weight: .regular)
        taskField.textColor = Theme.subtleText
        taskField.isBordered = false
        taskField.backgroundColor = .clear
        taskField.focusRingType = .none
        taskField.delegate = self
        taskField.translatesAutoresizingMaskIntoConstraints = false
        taskField.widthAnchor.constraint(equalToConstant: 260).isActive = true
        rightCol.addArrangedSubview(taskField)

        top.addArrangedSubview(rightCol)
        container.addArrangedSubview(top)

        // Action buttons row
        let actions = NSStackView()
        actions.orientation = .horizontal
        actions.spacing = 10
        actions.translatesAutoresizingMaskIntoConstraints = false
        actions.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true

        let primaryTitle: String = {
            switch engine.snapshot.status {
            case .running: return L10n.tr("pill.pause")
            case .paused, .pausedForPrayer: return L10n.tr("pill.resume")
            case .idle: return L10n.tr("pill.start")
            }
        }()
        let accent = Theme.phaseColor(for: engine.snapshot.phase)
        configureCardButton(primaryButton, title: primaryTitle, primary: true, accent: accent, height: 42, action: #selector(handleToggleFocus))
        primaryButton.widthAnchor.constraint(equalToConstant: 230).isActive = true

        let canUndo = (engine.undoState != nil && now <= (engine.undoState?.expiresAt ?? .distantPast))
        let secondaryTitle = canUndo ? L10n.tr("pill.undo") : L10n.tr("pill.reset")
        configureCardButton(secondaryButton, title: secondaryTitle, primary: false, accent: Theme.primaryText, height: 42, action: #selector(handleResetOrUndo))
        secondaryButton.widthAnchor.constraint(equalToConstant: 96).isActive = true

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
        row.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true

        let presets: [(FocusPreset, String)] = [
            (.classic25_5, "25/5"),
            (.deep50_10, "50/10"),
            (.custom, L10n.tr("settings.focus_custom"))
        ]
        let focusAccent = Theme.phaseColor(for: .focus)
        for (preset, title) in presets {
            let btn = NSButton(title: title, target: self, action: #selector(handlePresetTap(_:)))
            btn.tag = FocusPreset.allCases.firstIndex(of: preset) ?? 0
            btn.isBordered = false
            btn.wantsLayer = true
            btn.layer?.cornerRadius = 6
            let selected = (settings.focusPreset == preset)
            btn.layer?.backgroundColor = selected
                ? focusAccent.withAlphaComponent(0.22).cgColor
                : NSColor.white.withAlphaComponent(0.08).cgColor
            btn.attributedTitle = NSAttributedString(
                string: title,
                attributes: [
                    .foregroundColor: selected ? focusAccent : Theme.secondaryText,
                    .font: Theme.roundedFont(size: 11.5, weight: selected ? .bold : .semibold)
                ]
            )
            btn.translatesAutoresizingMaskIntoConstraints = false
            btn.heightAnchor.constraint(equalToConstant: 24).isActive = true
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
        countLabel.font = Theme.roundedFont(size: 11.5, weight: .semibold)
        countLabel.textColor = Theme.secondaryText
        row.addArrangedSubview(countLabel)

        return row
    }

    private func makeFooter() -> NSView {
        let footer = NSView()
        footer.translatesAutoresizingMaskIntoConstraints = false
        footer.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true
        footer.heightAnchor.constraint(equalToConstant: 28).isActive = true

        let settingsBtn = NSButton(title: "", target: self, action: #selector(handleSettings))
        settingsBtn.isBordered = false
        settingsBtn.attributedTitle = NSAttributedString(
            string: "⚙ \(L10n.tr("pill.settings"))",
            attributes: [.foregroundColor: Theme.secondaryText, .font: Theme.roundedFont(size: 12.5, weight: .semibold)]
        )
        settingsBtn.translatesAutoresizingMaskIntoConstraints = false
        footer.addSubview(settingsBtn)

        let aboutBtn = NSButton()
        aboutBtn.bezelStyle = .regularSquare
        aboutBtn.isBordered = false
        aboutBtn.imagePosition = .imageOnly
        aboutBtn.image = Theme.symbolImage("info.circle", pointSize: 13, weight: .semibold)
        aboutBtn.contentTintColor = Theme.secondaryText
        aboutBtn.toolTip = L10n.tr("menu.about")
        aboutBtn.setAccessibilityLabel(L10n.tr("menu.about"))
        aboutBtn.target = self
        aboutBtn.action = #selector(handleAbout)
        aboutBtn.translatesAutoresizingMaskIntoConstraints = false
        footer.addSubview(aboutBtn)

        // Centered upward collapse chevron matching the preview SVG
        let collapseBtn = NSButton()
        collapseBtn.bezelStyle = .regularSquare
        collapseBtn.isBordered = false
        collapseBtn.imagePosition = .imageOnly
        collapseBtn.image = Theme.symbolImage("chevron.compact.up", pointSize: 15, weight: .semibold)
        collapseBtn.contentTintColor = Theme.subtleText
        collapseBtn.toolTip = L10n.tr("a11y.collapse")
        collapseBtn.setAccessibilityLabel(L10n.tr("a11y.collapse"))
        collapseBtn.target = self
        collapseBtn.action = #selector(handleClose)
        collapseBtn.translatesAutoresizingMaskIntoConstraints = false
        footer.addSubview(collapseBtn)

        let quitBtn = NSButton(title: "", target: self, action: #selector(handleQuit))
        quitBtn.isBordered = false
        quitBtn.attributedTitle = NSAttributedString(
            string: "⏻ \(L10n.tr("pill.quit"))",
            attributes: [.foregroundColor: Theme.dangerText, .font: Theme.roundedFont(size: 12.5, weight: .semibold)]
        )
        quitBtn.translatesAutoresizingMaskIntoConstraints = false
        footer.addSubview(quitBtn)

        let closeBtn = NSButton(title: "", target: self, action: #selector(handleClose))
        closeBtn.isBordered = false
        closeBtn.attributedTitle = NSAttributedString(
            string: "✕ \(L10n.tr("pill.close"))",
            attributes: [.foregroundColor: Theme.secondaryText, .font: Theme.roundedFont(size: 12.5, weight: .semibold)]
        )
        closeBtn.translatesAutoresizingMaskIntoConstraints = false
        footer.addSubview(closeBtn)

        NSLayoutConstraint.activate([
            settingsBtn.leadingAnchor.constraint(equalTo: footer.leadingAnchor),
            settingsBtn.centerYAnchor.constraint(equalTo: footer.centerYAnchor),

            aboutBtn.leadingAnchor.constraint(equalTo: settingsBtn.trailingAnchor, constant: 6),
            aboutBtn.centerYAnchor.constraint(equalTo: footer.centerYAnchor),
            aboutBtn.widthAnchor.constraint(equalToConstant: 24),
            aboutBtn.heightAnchor.constraint(equalToConstant: 24),

            collapseBtn.centerXAnchor.constraint(equalTo: footer.centerXAnchor),
            collapseBtn.centerYAnchor.constraint(equalTo: footer.centerYAnchor),
            collapseBtn.widthAnchor.constraint(equalToConstant: 44),
            collapseBtn.heightAnchor.constraint(equalToConstant: 26),

            closeBtn.trailingAnchor.constraint(equalTo: footer.trailingAnchor),
            closeBtn.centerYAnchor.constraint(equalTo: footer.centerYAnchor),

            quitBtn.trailingAnchor.constraint(equalTo: closeBtn.leadingAnchor, constant: -10),
            quitBtn.centerYAnchor.constraint(equalTo: footer.centerYAnchor)
        ])

        return footer
    }

    private func makeDivider() -> NSView {
        let div = NSView()
        div.wantsLayer = true
        div.layer?.backgroundColor = Theme.dividerColor.cgColor
        div.translatesAutoresizingMaskIntoConstraints = false
        div.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true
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
        btn.layer?.cornerRadius = 11
        btn.target = self
        btn.action = action
        btn.translatesAutoresizingMaskIntoConstraints = false
        btn.heightAnchor.constraint(equalToConstant: height).isActive = true

        let fg: NSColor = primary ? .white : Theme.primaryText
        btn.layer?.backgroundColor = primary ? accent.cgColor : Theme.subtleSurface.cgColor
        btn.attributedTitle = NSAttributedString(
            string: title,
            attributes: [.foregroundColor: fg, .font: Theme.roundedFont(size: 14, weight: .bold)]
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
        let radius: CGFloat = 18
        visualEffect.frame = bounds
        earthBackdrop?.frame = bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tintLayer.frame = bounds
        tintLayer.cornerRadius = radius
        borderLayer.frame = bounds
        borderLayer.path = CGPath(roundedRect: bounds.insetBy(dx: 0.6, dy: 0.6), cornerWidth: radius, cornerHeight: radius, transform: nil)
        CATransaction.commit()

        tintLayer.backgroundColor = Theme.backdropTint(solid: solidBackground).cgColor
        borderLayer.strokeColor = Theme.borderStroke.cgColor
        dragHandle.layer?.backgroundColor = Theme.secondaryText.withAlphaComponent(0.45).cgColor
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
