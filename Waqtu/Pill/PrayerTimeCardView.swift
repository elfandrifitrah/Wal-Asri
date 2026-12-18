import AppKit
import ShalatCore

/// Clear, warm prayer-time arrival card matching Waqtu's dark-glass preview aesthetic.
@MainActor
final class PrayerTimeCardView: NSView {
    var onGoingToPray: (() -> Void)?
    var onDismiss: (() -> Void)?
    var onDragFinished: ((NSPoint) -> Void)?

    let preferredSize: NSSize

    private let visualEffect = NSVisualEffectView()
    private let tintLayer = CALayer()
    private let borderLayer = CAShapeLayer()
    private let dragHandle = NSView()

    private let iconHaloView = NSView()
    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "")
    private let prayButton = NSButton()
    private let okButton = NSButton()

    private let kind: PrayerKind
    private let isPreReminder: Bool
    private let solidBackground: Bool
    private var dragStartScreenPoint: NSPoint?
    private var dragStartWindowOrigin: NSPoint?
    private var didDrag: Bool = false

    init(
        kind: PrayerKind,
        title: String,
        subtitle: String,
        isPreReminder: Bool,
        solidBackground: Bool,
        opacity: Double
    ) {
        self.kind = kind
        self.isPreReminder = isPreReminder
        self.solidBackground = solidBackground
        self.preferredSize = isPreReminder
            ? NSSize(width: 332, height: 176)
            : NSSize(width: 344, height: 210)

        super.init(frame: NSRect(origin: .zero, size: preferredSize))
        wantsLayer = true
        setup(title: title, subtitle: subtitle, opacity: opacity)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup(title: String, subtitle: String, opacity: Double) {
        let radius: CGFloat = 18
        let accent = Theme.prayerColor(for: kind)

        visualEffect.material = .hudWindow
        visualEffect.blendingMode = .behindWindow
        visualEffect.state = (solidBackground || NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency) ? .inactive : .active
        visualEffect.alphaValue = CGFloat(opacity)
        visualEffect.wantsLayer = true
        visualEffect.layer?.cornerRadius = radius
        visualEffect.layer?.masksToBounds = true
        addSubview(visualEffect)

        tintLayer.cornerRadius = radius
        visualEffect.layer?.addSublayer(tintLayer)

        borderLayer.fillColor = NSColor.clear.cgColor
        borderLayer.lineWidth = 1.5
        layer?.addSublayer(borderLayer)

        dragHandle.wantsLayer = true
        dragHandle.layer?.cornerRadius = 2.0
        addSubview(dragHandle)

        iconHaloView.wantsLayer = true
        iconHaloView.layer?.backgroundColor = accent.withAlphaComponent(0.20).cgColor
        addSubview(iconHaloView)

        iconView.image = Theme.symbolImage(kind.sfSymbolName, pointSize: isPreReminder ? 22 : 26, weight: .semibold)
        iconView.contentTintColor = accent
        iconView.imageScaling = .scaleProportionallyDown
        iconHaloView.addSubview(iconView)

        titleLabel.stringValue = title
        titleLabel.font = Theme.roundedFont(size: isPreReminder ? 16 : 19, weight: .bold)
        titleLabel.alignment = .center
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1
        titleLabel.textColor = Theme.primaryText
        addSubview(titleLabel)

        subtitleLabel.stringValue = subtitle
        subtitleLabel.font = Theme.roundedFont(size: isPreReminder ? 14 : 16, weight: .semibold, monospacedDigits: true)
        subtitleLabel.alignment = .center
        subtitleLabel.lineBreakMode = .byTruncatingTail
        subtitleLabel.maximumNumberOfLines = 1
        subtitleLabel.textColor = Theme.subtleText
        addSubview(subtitleLabel)

        if isPreReminder {
            styleButton(okButton, title: L10n.tr("alert.ok"), primary: true, accent: accent, action: #selector(handleDismiss))
            addSubview(okButton)
        } else {
            styleButton(prayButton, title: L10n.tr("alert.going_to_pray"), primary: true, accent: accent, action: #selector(handleGoingToPray))
            addSubview(prayButton)

            styleButton(okButton, title: L10n.tr("alert.ok"), primary: false, accent: Theme.primaryText, action: #selector(handleDismiss))
            addSubview(okButton)
        }

        layoutSubviews()
        applyAppearance()
    }

    override func layout() {
        super.layout()
        layoutSubviews()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyAppearance()
    }

    private func layoutSubviews() {
        let w = bounds.width
        let h = bounds.height
        let radius: CGFloat = 18

        visualEffect.frame = bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tintLayer.frame = bounds
        tintLayer.cornerRadius = radius
        borderLayer.frame = bounds
        borderLayer.path = CGPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), cornerWidth: radius, cornerHeight: radius, transform: nil)
        CATransaction.commit()

        dragHandle.frame = NSRect(x: (w - 36) / 2, y: h - 13, width: 36, height: 4)

        if isPreReminder {
            let haloSize: CGFloat = 40
            iconHaloView.frame = NSRect(x: (w - haloSize) / 2, y: h - 62, width: haloSize, height: haloSize)
            iconHaloView.layer?.cornerRadius = haloSize / 2
            iconView.frame = iconHaloView.bounds.insetBy(dx: 7, dy: 7)

            titleLabel.frame = NSRect(x: 16, y: h - 94, width: w - 32, height: 24)
            subtitleLabel.frame = NSRect(x: 16, y: h - 118, width: w - 32, height: 20)
            okButton.frame = NSRect(x: 76, y: 16, width: w - 152, height: 40)
        } else {
            let haloSize: CGFloat = 46
            iconHaloView.frame = NSRect(x: (w - haloSize) / 2, y: h - 68, width: haloSize, height: haloSize)
            iconHaloView.layer?.cornerRadius = haloSize / 2
            iconView.frame = iconHaloView.bounds.insetBy(dx: 8, dy: 8)

            titleLabel.frame = NSRect(x: 16, y: h - 104, width: w - 32, height: 28)
            subtitleLabel.frame = NSRect(x: 16, y: h - 130, width: w - 32, height: 22)

            let pad: CGFloat = 18
            let gap: CGFloat = 10
            let okWidth: CGFloat = 96
            let prayWidth = max(140, w - (pad * 2) - gap - okWidth)
            prayButton.frame = NSRect(x: pad, y: 18, width: prayWidth, height: 42)
            okButton.frame = NSRect(x: pad + prayWidth + gap, y: 18, width: okWidth, height: 42)
        }
    }

    private func styleButton(_ btn: NSButton, title: String, primary: Bool, accent: NSColor, action: Selector) {
        btn.title = title
        btn.isBordered = false
        btn.wantsLayer = true
        btn.layer?.cornerRadius = 12
        btn.target = self
        btn.action = action
        let fg: NSColor = primary ? .white : Theme.primaryText
        btn.layer?.backgroundColor = primary ? accent.cgColor : Theme.subtleSurface.cgColor
        btn.attributedTitle = NSAttributedString(
            string: title,
            attributes: [
                .foregroundColor: fg,
                .font: Theme.roundedFont(size: 14, weight: .bold)
            ]
        )
    }

    private func applyAppearance() {
        let accent = Theme.prayerColor(for: kind)
        tintLayer.backgroundColor = Theme.backdropTint(solid: solidBackground).cgColor
        borderLayer.strokeColor = accent.withAlphaComponent(0.55).cgColor
        dragHandle.layer?.backgroundColor = Theme.secondaryText.withAlphaComponent(0.45).cgColor
    }

    @objc private func handleGoingToPray() { onGoingToPray?() }
    @objc private func handleDismiss() { onDismiss?() }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Esc
            onDismiss?()
        } else {
            super.keyDown(with: event)
        }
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
        if didDrag, let panel = window as? FloatingPanel {
            panel.clampToVisibleScreen()
            onDragFinished?(panel.frame.origin)
        }
    }
}
