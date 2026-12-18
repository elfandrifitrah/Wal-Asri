import AppKit
import QuartzCore

/// Ultra-lightweight Core Animation progress ring.
/// Updating progress touches only a single CAShapeLayer.strokeEnd property (zero layout passes).
@MainActor
final class FocusRingView: NSView {
    private let trackLayer = CAShapeLayer()
    private let progressLayer = CAShapeLayer()

    var lineWidth: CGFloat = 2.5 {
        didSet {
            trackLayer.lineWidth = lineWidth
            progressLayer.lineWidth = lineWidth
            updatePaths()
        }
    }

    var ringColor: NSColor = .systemOrange {
        didSet { applyColors() }
    }

    var progress: Double = 0 {
        didSet {
            let clamped = CGFloat(min(1.0, max(0.0, progress)))
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            progressLayer.strokeEnd = clamped
            CATransaction.commit()
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        setupLayers()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
        setupLayers()
    }

    private func setupLayers() {
        guard let root = layer else { return }

        trackLayer.fillColor = NSColor.clear.cgColor
        trackLayer.lineWidth = lineWidth
        trackLayer.lineCap = .round
        root.addSublayer(trackLayer)

        progressLayer.fillColor = NSColor.clear.cgColor
        progressLayer.lineWidth = lineWidth
        progressLayer.lineCap = .round
        progressLayer.strokeStart = 0
        progressLayer.strokeEnd = 0
        root.addSublayer(progressLayer)

        applyColors()
    }

    override func layout() {
        super.layout()
        updatePaths()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    private func updatePaths() {
        let inset = lineWidth / 2.0 + 0.5
        let rect = bounds.insetBy(dx: inset, dy: inset)
        guard rect.width > 1, rect.height > 1 else { return }

        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2.0
        // Start from 12 o'clock (pi/2) going clockwise in macOS Core Graphics coordinates (decreasing angle)
        let path = CGMutablePath()
        path.addArc(
            center: center,
            radius: radius,
            startAngle: .pi / 2.0,
            endAngle: .pi / 2.0 - 2.0 * .pi,
            clockwise: true
        )

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        trackLayer.frame = bounds
        trackLayer.path = path
        progressLayer.frame = bounds
        progressLayer.path = path
        CATransaction.commit()
    }

    private func applyColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            trackLayer.strokeColor = Theme.dividerColor.cgColor
            progressLayer.strokeColor = ringColor.cgColor
        }
    }
}
