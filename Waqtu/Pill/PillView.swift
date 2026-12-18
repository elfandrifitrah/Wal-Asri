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

/// Plain AppKit + Core Animation floating pill.
/// Compact by default (size S = 13pt), scales cleanly across S / M / L / XL,
/// handles drag-vs-click cleanly, and updates text/ring without full view re-renders.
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
        borderLayer.lineWidth = 1.0
        layer?.addSublayer(borderLayer)

        prayerIconView.imageScaling = .scaleProportionallyDown
        prayerIconView.setAccessibilityElement(false)
        addSubview(prayerIconView)

        prayerLabel.lineBreakMode = .byClipping
        prayerLabel.maximumNumberOfLines = 1
        prayerLabel.textColor = .labelColor
        addSubview(prayerLabel)

        dividerView.wantsLayer = true
        addSubview(dividerView)

        addSubview(ringView)

        focusLabel.lineBreakMode = .byClipping
        focusLabel.maximumNumberOfLines = 1
        focusLabel.textColor = .labelColor
        addSubview(focusLabel)

        configureIconButton(playButton, action: #selector(handlePlayTap))
        addSubview(playButton)

        configureIconButton(muteButton, action: #selector(handleMuteTap))
        addSubview(muteButton)

        expandChevronView.imageScaling = .scaleProportionallyDown
        expandChevronView.alphaValue = 0.6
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
        button.layer?.cornerRadius = 8
    }

    /// Updates pill contents and returns the ideal intrinsic NSSize for the panel.
    func update(state: PillRenderState) -> NSSize {
        currentState = state

        let scale = CGFloat(state.pillSize.scaleFactor)
        let fontSize = CGFloat(state.pillSize.fontSize)
        let iconPt = max(13, fontSize * 1.05)

        // Prayer side (clock time only — zero ticking!)
        prayerIconView.image = Theme.symbolImage(state.prayerKind.sfSymbolName, pointSize: iconPt, weight: .semibold)
        prayerIconView.contentTintColor = Theme.prayerColor(for: state.prayerKind)

        prayerLabel.font = Theme.roundedFont(size: fontSize, weight: .semibold, monospacedDigits: true)
        prayerLabel.stringValue = "\(state.prayerName) \(state.prayerClock)"
        prayerLabel.setAccessibilityLabel(L10n.tr("a11y.next_prayer", state.prayerName, state.prayerClock))

        // Focus side
        ringView.lineWidth = max(2.2, 2.4 * scale)
        ringView.ringColor = Theme.phaseColor(for: state.focusPhase)
        ringView.progress = state.focusProgress

        focusLabel.font = Theme.roundedFont(size: fontSize, weight: .medium, monospacedDigits: true)
        focusLabel.stringValue = state.focusLabel

        let playSymbol = (state.focusStatus == .running) ? "pause.fill" : "play.fill"
        playButton.image = Theme.symbolImage(playSymbol, pointSize: max(12, fontSize * 0.92), weight: .semibold)
        playButton.contentTintColor = Theme.phaseColor(for: state.focusPhase)
        if state.focusStatus == .running {
            playButton.toolTip = L10n.tr("pill.pause")
            playButton.setAccessibilityLabel(L10n.tr("a11y.pause_focus", state.focusLabel))
        } else {
            playButton.toolTip = L10n.tr("pill.start")
            playButton.setAccessibilityLabel(L10n.tr("a11y.start_focus"))
        }

        let muteSymbol = state.isMuted ? "bell.slash.fill" : "bell.fill"
        muteButton.image = Theme.symbolImage(muteSymbol, pointSize: max(12, fontSize * 0.92), weight: .medium)
        muteButton.contentTintColor = state.isMuted ? .systemOrange : .secondaryLabelColor
        muteButton.toolTip = state.isMuted ? L10n.tr("a11y.unmute") : L10n.tr("a11y.mute")
        muteButton.setAccessibilityLabel(muteButton.toolTip ?? "")

        expandChevronView.image = Theme.symbolImage("chevron.compact.down", pointSize: max(11, fontSize * 0.9), weight: .semibold)
        expandChevronView.contentTintColor = .secondaryLabelColor
        expandChevronView.toolTip = L10n.tr("a11y.expand")

        applyBackdrop(solid: state.solidBackground, opacity: state.opacity)

        // Always recompute ideal pill size & layout so collapsing from ExpandedCardView never inherits card dimensions.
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

        effectiveAppearance.performAsCurrentDrawingAppearance {
            borderLayer.strokeColor = color.cgColor
        }
        let widthAnim = CABasicAnimation(keyPath: "lineWidth")
        widthAnim.fromValue = 1.0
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
        let gap = round(6 * scale)
        let iconSize = round(18 * scale)
        let ringSize = round(18 * scale)
        let btnSize = max(28, round(28 * scale))
        // Extra bottom space for the subtle centered downward expand chevron
        let height = max(46, round(46 * scale))

        let prayerWidth = ceil(prayerLabel.intrinsicContentSize.width)
        let focusWidth = max(ceil(focusLabel.intrinsicContentSize.width), ceil(46 * scale))

        let width = hPad
            + iconSize + gap + prayerWidth
            + round(10 * scale) + 1 + round(10 * scale)
            + ringSize + gap + focusWidth + round(4 * scale)
            + btnSize + round(2 * scale)
            + btnSize
            + round(10 * scale)

        return NSSize(width: width, height: height)
    }

    private func layoutContents(scale: CGFloat) {
        let h = bounds.height
        let radius = min(h / 2.0, round(22 * scale))
        let hPad = round(14 * scale)
        let gap = round(6 * scale)
        let iconSize = round(18 * scale)
        let ringSize = round(18 * scale)
        let btnSize = max(28, round(28 * scale))
        let chevronH = round(9 * scale)
        let chevronW = round(20 * scale)
        // Shift main content row slightly up so bottom-center expand chevron breathes cleanly
        let rowCenterY = (h + round(6 * scale)) / 2.0

        visualEffect.frame = bounds
        visualEffect.layer?.cornerRadius = radius
        visualEffect.layer?.masksToBounds = true

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tintLayer.frame = bounds
        tintLayer.cornerRadius = radius
        borderLayer.frame = bounds
        borderLayer.path = CGPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), cornerWidth: radius, cornerHeight: radius, transform: nil)
        CATransaction.commit()

        var x = hPad

        prayerIconView.frame = NSRect(x: x, y: rowCenterY - iconSize / 2, width: iconSize, height: iconSize)
        x += iconSize + gap

        let pSize = prayerLabel.intrinsicContentSize
        prayerLabel.frame = NSRect(x: x, y: rowCenterY - pSize.height / 2, width: ceil(pSize.width), height: ceil(pSize.height))
        x += ceil(pSize.width) + round(10 * scale)

        let divH = round((h - chevronH) * 0.52)
        dividerView.frame = NSRect(x: x, y: rowCenterY - divH / 2, width: 1, height: divH)
        x += 1 + round(10 * scale)

        ringView.frame = NSRect(x: x, y: rowCenterY - ringSize / 2, width: ringSize, height: ringSize)
        x += ringSize + gap

        let fSize = focusLabel.intrinsicContentSize
        let fWidth = max(ceil(fSize.width), ceil(46 * scale))
        focusLabel.frame = NSRect(x: x, y: rowCenterY - fSize.height / 2, width: fWidth, height: ceil(fSize.height))
        x += fWidth + round(4 * scale)

        playButton.frame = NSRect(x: x, y: rowCenterY - btnSize / 2, width: btnSize, height: btnSize)
        x += btnSize + round(2 * scale)

        muteButton.frame = NSRect(x: x, y: rowCenterY - btnSize / 2, width: btnSize, height: btnSize)

        expandChevronView.frame = NSRect(
            x: (bounds.width - chevronW) / 2.0,
            y: round(2 * scale),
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
        expandChevronView.alphaValue = 0.95
    }

    override func mouseExited(with event: NSEvent) {
        expandChevronView.alphaValue = 0.6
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
        visualEffect.isHidden = false
        let useSolid = solid || reduceTrans
        visualEffect.state = useSolid ? .inactive : .active
        applyColorsForAppearance()
    }

    private func applyColorsForAppearance() {
        let solid = currentState?.solidBackground ?? false
        effectiveAppearance.performAsCurrentDrawingAppearance {
            tintLayer.backgroundColor = Theme.backdropTint(solid: solid).cgColor
            borderLayer.strokeColor = Theme.borderStroke.cgColor
            dividerView.layer?.backgroundColor = Theme.dividerColor.cgColor
        }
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
