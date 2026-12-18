import AppKit
import SwiftUI

@MainActor
final class OnboardingWindowController: NSWindowController, NSWindowDelegate {
    private let onCloseCallback: () -> Void

    init(coordinator: AppCoordinator, onClose: @escaping () -> Void) {
        self.onCloseCallback = onClose
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 470),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: true
        )
        window.title = L10n.tr("app.full_name")
        WaqtuStyle.applyWindowChrome(window)
        window.center()
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self

        let view = OnboardingView(coordinator: coordinator) { [weak window] in
            window?.close()
        }
        window.contentViewController = NSHostingController(rootView: view)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func windowWillClose(_ notification: Notification) {
        window?.contentViewController = nil
        onCloseCallback()
    }
}
