import AppKit
import ShalatCore

/// Non-activating floating NSPanel that stays across all Spaces and full-screen apps
/// without stealing focus when clicking Play/Pause or Mute.
@MainActor
final class FloatingPanel: NSPanel {
    /// Set to true only while the expanded card's text field needs keyboard typing.
    var allowsKeyboardFocus: Bool = false

    override var canBecomeKey: Bool { allowsKeyboardFocus }
    override var canBecomeMain: Bool { false }

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        isOpaque = false
        backgroundColor = .clear
        appearance = NSAppearance(named: .darkAqua)
        hasShadow = true
        hidesOnDeactivate = false
        isMovable = false
        isMovableByWindowBackground = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        applyPinMode(.alwaysOnTop)
    }

    func applyPinMode(_ mode: WindowPinMode) {
        switch mode {
        case .alwaysOnTop:
            level = .floating
            collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            orderFrontRegardless()
        case .pinnedToDesktop:
            let desktopLevel = Int(CGWindowLevelForKey(.desktopIconWindow)) + 1
            level = NSWindow.Level(rawValue: desktopLevel)
            collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            orderFrontRegardless()
        case .hiddenToMenuBar:
            orderOut(nil)
        }
    }

    /// Clamps the panel frame inside a visible display so disconnecting a monitor never loses the pill.
    func clampToVisibleScreen() {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }

        let targetScreen = screens.first(where: { $0.visibleFrame.intersects(frame) })
            ?? NSScreen.main
            ?? screens[0]

        let visible = targetScreen.visibleFrame
        let margin: CGFloat = 12
        var origin = frame.origin

        let maxX = max(visible.minX + margin, visible.maxX - frame.width - margin)
        let maxY = max(visible.minY + margin, visible.maxY - frame.height - margin)

        origin.x = min(max(origin.x, visible.minX + margin), maxX)
        origin.y = min(max(origin.y, visible.minY + margin), maxY)
        setFrameOrigin(origin)
    }

    /// Places the pill in the top-right corner of the primary display on first launch.
    func placeInDefaultPosition() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let visible = screen.visibleFrame
        let x = visible.maxX - frame.width - 24
        let y = visible.maxY - frame.height - 24
        setFrameOrigin(NSPoint(x: x, y: y))
    }

    /// Resizes smoothly while anchoring the top-left edge and keeping the window inside the visible screen.
    func resizeKeepingAnchor(to newSize: NSSize) {
        // Clear any Auto Layout minimum size left over from an expanded card so shrinking back to pill always works.
        minSize = NSSize(width: 80, height: 32)
        contentMinSize = NSSize(width: 80, height: 32)

        let old = frame
        let topY = old.maxY
        let newOrigin = NSPoint(x: old.minX, y: topY - newSize.height)
        setFrame(NSRect(origin: newOrigin, size: newSize), display: true, animate: false)
        contentView?.frame = NSRect(origin: .zero, size: newSize)
        contentView?.layoutSubtreeIfNeeded()
        clampToVisibleScreen()
    }
}
