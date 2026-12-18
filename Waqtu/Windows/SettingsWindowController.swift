import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private let onCloseCallback: () -> Void

    init(coordinator: AppCoordinator, onClose: @escaping () -> Void) {
        self.onCloseCallback = onClose
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 620),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: true
        )
        window.title = L10n.tr("settings.title")
        WaqtuStyle.applyWindowChrome(window)
        window.center()
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self

        let view = SettingsView(coordinator: coordinator)
        let hosting = NSHostingController(rootView: view)
        window.contentViewController = hosting
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func windowWillClose(_ notification: Notification) {
        window?.contentViewController = nil
        onCloseCallback()
    }
}
