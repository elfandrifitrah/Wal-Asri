import AppKit
import QuartzCore
import ShalatCore

/// Data rendered by the compact horizontal floating pill (pure value struct, zero retain cycles).
struct PillRenderState: Equatable {
    let prayerKind: PrayerKind
    let prayerName: String
    let prayerClock: String
    let focusPhase: FocusPhase
    let focusStatus: FocusStatus
    let focusLabel: String
    let focusProgress: Double
    let isMuted: Bool
    let pillSize: PillSize
    let solidBackground: Bool
    let opacity: Double
}

/// Plain AppKit + Core Animation floating pill matching Waqtu's dark-glass preview aesthetic.
@MainActor
final class PillView: NSView {
    var onExpand: (() -> Void)?
    var onToggleFocus: (() -> Void)?
    var onMuteClick: ((NSView) -> Void)?
    var onDragFinished: ((NSPoint) -> Void)?
    var contextMenuProvider: (() -> NSMenu)?

    private let visualEffect = NSVisualEffectView()
    private let tintLayer = CALayer()
    private let borderLayer = CAShapeLayer()

    private let prayerHaloView = NSView()
    private let prayerIconView = NSImageView()
    private let prayerLabel = NSTextField(labelWithString: "")
    private let dividerView = NSView()
    private let ringView = FocusRingView()
    private let focusLabel = NSTextField(labelWithString: "")
    private let playButton = NSButton()
    private let muteButton = NSButton()
    private let expandChevronView = NSImageView()

    private var currentState: PillRenderState?
    private var hoverTrackingArea: NSTrackingArea?
    private var dragStartScreenPoint: NSPoint?
    private var dragStartWindowOrigin: NSPoint?
    private var didDrag: Bool = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        setupSubviews()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
        setupSubviews()
    }

    private func setupSubviews() {
        visualEffect.material = .hudWindow
        visualEffect.blendingMode = .behindWindow
        visualEffect.state = .active
        visualEffect.wantsLayer = true
        addSubview(visualEffect)

        tintLayer.masksToBounds = true
        visualEffect.layer?.addSublayer(tintLayer)

        borderLayer.fillColor = NSColor.clear.cgColor
        borderLayer.lineWidth = 1.2
        layer?.addSublayer(borderLayer)

        prayerHaloView.wantsLayer = true
        addSubview(prayerHaloView)

        prayerIconView.imageScaling = .scaleProportionallyDown
        prayerIconView.setAccessibilityElement(false)
        prayerHaloView.addSubview(prayerIconView)

        prayerLabel.lineBreakMode = .byClipping
        prayerLabel.maximumNumberOfLines = 1
        prayerLabel.textColor = Theme.primaryText
        addSubview(prayerLabel)

        dividerView.wantsLayer = true
        addSubview(dividerView)

        addSubview(ringView)

        focusLabel.lineBreakMode = .byClipping
        focusLabel.maximumNumberOfLines = 1
        focusLabel.textColor = Theme.primaryText
        addSubview(focusLabel)

        configureIconButton(playButton, action: #selector(handlePlayTap))
        addSubview(playButton)

        configureIconButton(muteButton, action: #selector(handleMuteTap))
        addSubview(muteButton)

        expandChevronView.imageScaling = .scaleProportionallyDown
        expandChevronView.alphaValue = 0.72
        expandChevronView.setAccessibilityElement(false)
        addSubview(expandChevronView)
    }

    private func configureIconButton(_ button: NSButton, action: Selector) {
        button.bezelStyle = .regularSquare
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.target = self
        button.action = action
        button.wantsLayer = true
    }

    /// Updates pill contents and returns the ideal intrinsic NSSize for the panel.
    func update(state: PillRenderState) -> NSSize {
        currentState = state

        let scale = CGFloat(state.pillSize.scaleFactor)
        let fontSize = CGFloat(state.pillSize.fontSize) + 1.0 // Crisp 14pt at size S matching preview
        let iconPt = max(13, fontSize * 0.95)
        let prayerAccent = Theme.prayerColor(for: state.prayerKind)
        let phaseAccent = Theme.phaseColor(for: state.focusPhase)

        // Prayer icon inside soft circular accent halo
        prayerHaloView.layer?.backgroundColor = prayerAccent.withAlphaComponent(0.22).cgColor
        prayerIconView.image = Theme.symbolImage(state.prayerKind.sfSymbolName, pointSize: iconPt, weight: .semibold)
        prayerIconView.contentTintColor = prayerAccent

        prayerLabel.font = Theme.roundedFont(size: fontSize, weight: .bold, monospacedDigits: true)
        prayerLabel.textColor = Theme.primaryText
        prayerLabel.stringValue = "\(state.prayerName) \(state.prayerClock)"
        prayerLabel.setAccessibilityLabel(L10n.tr("a11y.next_prayer", state.prayerName, state.prayerClock))

        // Focus ring & readout
        ringView.lineWidth = max(2.4, 2.5 * scale)
        ringView.ringColor = phaseAccent
        ringView.progress = state.focusProgress

        focusLabel.font = Theme.roundedFont(size: fontSize, weight: .semibold, monospacedDigits: true)
        focusLabel.textColor = (state.focusPhase == .focus)
            ? Theme.primaryText
            : NSColor(srgbRed: 0.655, green: 0.953, blue: 0.816, alpha: 1) // soft mint for Rest
        focusLabel.stringValue = state.focusLabel

        // Tinted rounded-square Play/Pause button
        let playSymbol = (state.focusStatus == .running) ? "pause.fill" : "play.fill"
        playButton.image = Theme.symbolImage(playSymbol, pointSize: max(12, fontSize * 0.86), weight: .bold)
        playButton.contentTintColor = phaseAccent
        playButton.layer?.backgroundColor = phaseAccent.withAlphaComponent(0.18).cgColor
        if state.focusStatus == .running {
            playButton.toolTip = L10n.tr("pill.pause")
            playButton.setAccessibilityLabel(L10n.tr("a11y.pause_focus", state.focusLabel))
        } else {
            playButton.toolTip = L10n.tr("pill.start")
            playButton.setAccessibilityLabel(L10n.tr("a11y.start_focus"))
        }

        // Circular Mute button
        let muteSymbol = state.isMuted ? "bell.slash.fill" : "bell.fill"
        muteButton.image = Theme.symbolImage(muteSymbol, pointSize: max(12, fontSize * 0.86), weight: .medium)
        muteButton.contentTintColor = state.isMuted ? Theme.prayerColor(for: .asr) : Theme.subtleText
        muteButton.layer?.backgroundColor = state.isMuted
            ? Theme.prayerColor(for: .asr).withAlphaComponent(0.22).cgColor
            : NSColor.white.withAlphaComponent(0.08).cgColor
        muteButton.toolTip = state.isMuted ? L10n.tr("a11y.unmute") : L10n.tr("a11y.mute")
        muteButton.setAccessibilityLabel(muteButton.toolTip ?? "")

        expandChevronView.image = Theme.symbolImage("chevron.compact.down", pointSize: max(12, fontSize * 0.9), weight: .semibold)
        expandChevronView.contentTintColor = Theme.subtleText
        expandChevronView.toolTip = L10n.tr("a11y.expand")

        applyBackdrop(solid: state.solidBackground, opacity: state.opacity)

        let ideal = computeIdealSize(scale: scale)
        frame.size = ideal
        layoutContents(scale: scale)
        return ideal
    }

    /// Lightweight per-second update called ONLY when Focus is running and pill is visible.
    func updateFocusTick(label: String, progress: Double) {
        focusLabel.stringValue = label
        ringView.progress = progress
        playButton.setAccessibilityLabel(L10n.tr("a11y.pause_focus", label))
    }

    /// Finite 3-pulse soft glow when prayer time arrives (disabled automatically under Reduce Motion).
    func triggerPrayerGlow(color: NSColor) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        borderLayer.removeAnimation(forKey: "prayerGlow")
        borderLayer.strokeColor = color.cgColor

        let widthAnim = CABasicAnimation(keyPath: "lineWidth")
        widthAnim.fromValue = 1.2
        widthAnim.toValue = 3.2
        widthAnim.duration = 0.65
        widthAnim.autoreverses = true
        widthAnim.repeatCount = 3
        widthAnim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        borderLayer.add(widthAnim, forKey: "prayerGlow")

        DispatchQueue.main.asyncAfter(deadline: .now() + 4.1) { [weak self] in
            self?.applyColorsForAppearance()
        }
    }

    private func computeIdealSize(scale: CGFloat) -> NSSize {
        let hPad = round(14 * scale)
        let gap = round(8 * scale)
        let haloSize = round(24 * scale)
        let ringSize = round(20 * scale)
        let btnSize = max(28, round(28 * scale))
        let height = max(52, round(52 * scale))

        let prayerWidth = ceil(prayerLabel.intrinsicContentSize.width)
        let focusWidth = max(ceil(focusLabel.intrinsicContentSize.width), ceil(48 * scale))

        let width = hPad
            + haloSize + gap + prayerWidth
            + round(12 * scale) + 1 + round(12 * scale)
            + ringSize + gap + focusWidth + round(10 * scale)
            + btnSize + round(6 * scale)
            + btnSize
            + hPad

        return NSSize(width: width, height: height)
    }

    private func layoutContents(scale: CGFloat) {
        let h = bounds.height
        let radius = h / 2.0
        let hPad = round(14 * scale)
        let gap = round(8 * scale)
        let haloSize = round(24 * scale)
        let iconInset = round(4 * scale)
        let ringSize = round(20 * scale)
        let btnSize = max(28, round(28 * scale))
        let chevronH = round(9 * scale)
        let chevronW = round(22 * scale)
        let rowCenterY = (h + round(7 * scale)) / 2.0

        visualEffect.frame = bounds
        visualEffect.layer?.cornerRadius = radius
        visualEffect.layer?.masksToBounds = true

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tintLayer.frame = bounds
        tintLayer.cornerRadius = radius
        borderLayer.frame = bounds
        borderLayer.path = CGPath(roundedRect: bounds.insetBy(dx: 0.6, dy: 0.6), cornerWidth: radius, cornerHeight: radius, transform: nil)
        CATransaction.commit()

        var x = hPad

        prayerHaloView.frame = NSRect(x: x, y: rowCenterY - haloSize / 2, width: haloSize, height: haloSize)
        prayerHaloView.layer?.cornerRadius = haloSize / 2
        prayerIconView.frame = NSRect(
            x: iconInset,
            y: iconInset,
            width: haloSize - iconInset * 2,
            height: haloSize - iconInset * 2
        )
        x += haloSize + gap

        let pSize = prayerLabel.intrinsicContentSize
        prayerLabel.frame = NSRect(x: x, y: rowCenterY - pSize.height / 2, width: ceil(pSize.width), height: ceil(pSize.height))
        x += ceil(pSize.width) + round(12 * scale)

        let divH = round(24 * scale)
        dividerView.frame = NSRect(x: x, y: rowCenterY - divH / 2, width: 1, height: divH)
        x += 1 + round(12 * scale)

        ringView.frame = NSRect(x: x, y: rowCenterY - ringSize / 2, width: ringSize, height: ringSize)
        x += ringSize + gap

        let fSize = focusLabel.intrinsicContentSize
        let fWidth = max(ceil(fSize.width), ceil(48 * scale))
        focusLabel.frame = NSRect(x: x, y: rowCenterY - fSize.height / 2, width: fWidth, height: ceil(fSize.height))
        x += fWidth + round(10 * scale)

        playButton.frame = NSRect(x: x, y: rowCenterY - btnSize / 2, width: btnSize, height: btnSize)
        playButton.layer?.cornerRadius = round(8 * scale)
        x += btnSize + round(6 * scale)

        muteButton.frame = NSRect(x: x, y: rowCenterY - btnSize / 2, width: btnSize, height: btnSize)
        muteButton.layer?.cornerRadius = btnSize / 2

        expandChevronView.frame = NSRect(
            x: (bounds.width - chevronW) / 2.0,
            y: round(2.5 * scale),
            width: chevronW,
            height: chevronH
        )
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = hoverTrackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        expandChevronView.alphaValue = 1.0
    }

    override func mouseExited(with event: NSEvent) {
        expandChevronView.alphaValue = 0.72
    }

    override func layout() {
        super.layout()
        if let state = currentState {
            layoutContents(scale: CGFloat(state.pillSize.scaleFactor))
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColorsForAppearance()
    }

    private func applyBackdrop(solid: Bool, opacity: Double) {
        let reduceTrans = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        visualEffect.alphaValue = CGFloat(opacity)
        let useSolid = solid || reduceTrans
        visualEffect.state = useSolid ? .inactive : .active
        applyColorsForAppearance()
    }

    private func applyColorsForAppearance() {
        let solid = currentState?.solidBackground ?? false
        tintLayer.backgroundColor = Theme.backdropTint(solid: solid).cgColor
        borderLayer.strokeColor = Theme.borderStroke.cgColor
        dividerView.layer?.backgroundColor = Theme.dividerColor.cgColor
    }

    // MARK: - Actions & Mouse Handling (Drag vs Click)

    @objc private func handlePlayTap() {
        onToggleFocus?()
    }

    @objc private func handleMuteTap() {
        onMuteClick?(muteButton)
    }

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
        if didDrag {
            if let panel = window as? FloatingPanel {
                panel.clampToVisibleScreen()
                onDragFinished?(panel.frame.origin)
            }
        } else {
            onExpand?()
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        contextMenuProvider?()
    }
}
