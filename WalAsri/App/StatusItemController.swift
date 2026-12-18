import AppKit
import ShalatCore

/// Persistent macOS Menu Bar status item.
/// Always present so the app is never unreachable even when the floating pill is hidden.
@MainActor
final class StatusItemController {
    private let statusItem: NSStatusItem
    private weak var coordinator: AppCoordinator?

    init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        configureButton()
    }

    private func configureButton() {
        guard let button = statusItem.button else { return }
        button.imagePosition = .imageLeading
        button.font = Theme.roundedFont(size: 12, weight: .medium, monospacedDigits: true)
    }

    func update(
        nextPrayer: PrayerEntry?,
        focusSnapshot: FocusSnapshot,
        focusRemaining: TimeInterval,
        settings: AppSettings,
        now: Date
    ) {
        guard let button = statusItem.button else { return }
        if focusSnapshot.status == .running {
            let symbol = (focusSnapshot.phase == .focus) ? "timer" : "leaf.fill"
            button.image = Theme.symbolImage(symbol, pointSize: 13, weight: .semibold)
            button.title = " \(L10n.formatDurationMMSS(focusRemaining))"
        } else if let next = nextPrayer {
            button.image = Theme.symbolImage(next.kind.sfSymbolName, pointSize: 13, weight: .semibold)
            let clock = L10n.formatClock(next.time, timeZone: settings.location.timeZone, preference: settings.timeFormat)
            button.title = " \(clock)"
            let name = L10n.prayerName(next.kind, isJumuah: next.isJumuah)
            button.toolTip = "\(name) \(clock)"
        } else {
            button.image = Theme.symbolImage("moon.stars.fill", pointSize: 13, weight: .semibold)
            button.title = ""
        }
        statusItem.menu = buildMenu(settings: settings, focusSnapshot: focusSnapshot, now: now)
    }

    func buildContextMenu(settings: AppSettings, focusSnapshot: FocusSnapshot, now: Date) -> NSMenu {
        buildMenu(settings: settings, focusSnapshot: focusSnapshot, now: now)
    }

    private func buildMenu(settings: AppSettings, focusSnapshot: FocusSnapshot, now: Date) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        // Show / Hide floating pill
        let isHidden = (settings.pinMode == .hiddenToMenuBar)
        let togglePillItem = NSMenuItem(
            title: isHidden ? L10n.tr("menu.show_pill") : L10n.tr("menu.hide_pill"),
            action: #selector(handleTogglePillVisibility),
            keyEquivalent: ""
        )
        togglePillItem.target = self
        menu.addItem(togglePillItem)

        // Placement submenu / radio items
        let pinTop = NSMenuItem(title: L10n.tr("menu.pin_top"), action: #selector(handlePinTop), keyEquivalent: "")
        pinTop.target = self
        pinTop.state = (settings.pinMode == .alwaysOnTop) ? .on : .off
        menu.addItem(pinTop)

        let pinDesk = NSMenuItem(title: L10n.tr("menu.pin_desktop"), action: #selector(handlePinDesktop), keyEquivalent: "")
        pinDesk.target = self
        pinDesk.state = (settings.pinMode == .pinnedToDesktop) ? .on : .off
        menu.addItem(pinDesk)

        menu.addItem(.separator())

        // Focus Start / Pause
        let focusTitle = (focusSnapshot.status == .running)
            ? "\(L10n.tr("pill.pause")) \(L10n.tr("pill.focus"))"
            : "\(L10n.tr("pill.start")) \(L10n.tr("pill.focus"))"
        let focusItem = NSMenuItem(title: focusTitle, action: #selector(handleToggleFocus), keyEquivalent: "")
        focusItem.target = self
        menu.addItem(focusItem)

        // Pill Size submenu
        let sizeParent = NSMenuItem(title: L10n.tr("menu.size"), action: nil, keyEquivalent: "")
        let sizeMenu = NSMenu()
        let sizeLabels: [(PillSize, String)] = [
            (.small, L10n.tr("size.small")),
            (.medium, L10n.tr("size.medium")),
            (.large, L10n.tr("size.large")),
            (.extraLarge, L10n.tr("size.xlarge"))
        ]
        for (idx, pair) in sizeLabels.enumerated() {
            let item = NSMenuItem(title: pair.1, action: #selector(handleSelectSize(_:)), keyEquivalent: "")
            item.tag = idx
            item.target = self
            item.state = (settings.pillSize == pair.0) ? .on : .off
            sizeMenu.addItem(item)
        }
        sizeParent.submenu = sizeMenu
        menu.addItem(sizeParent)

        // Mute options
        menu.addItem(.separator())
        if settings.isMuted(at: now) {
            let unmute = NSMenuItem(title: L10n.tr("menu.unmute"), action: #selector(handleUnmute), keyEquivalent: "")
            unmute.target = self
            menu.addItem(unmute)
        } else {
            let m1 = NSMenuItem(title: L10n.tr("menu.mute_1h"), action: #selector(handleMute1h), keyEquivalent: "")
            m1.target = self
            menu.addItem(m1)
            let m2 = NSMenuItem(title: L10n.tr("menu.mute_next"), action: #selector(handleMuteNext), keyEquivalent: "")
            m2.target = self
            menu.addItem(m2)
            let m3 = NSMenuItem(title: L10n.tr("menu.mute_forever"), action: #selector(handleMuteForever), keyEquivalent: "")
            m3.target = self
            menu.addItem(m3)
        }

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: L10n.tr("menu.settings"), action: #selector(handleOpenSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let aboutItem = NSMenuItem(title: L10n.tr("menu.about"), action: #selector(handleOpenAbout), keyEquivalent: "")
        aboutItem.target = self
        menu.addItem(aboutItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: L10n.tr("menu.quit"), action: #selector(handleQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    @objc private func handleTogglePillVisibility() { coordinator?.togglePillVisibility() }
    @objc private func handlePinTop() { coordinator?.setPinMode(.alwaysOnTop) }
    @objc private func handlePinDesktop() { coordinator?.setPinMode(.pinnedToDesktop) }
    @objc private func handleToggleFocus() { coordinator?.handleToggleFocusFromPill() }
    @objc private func handleMute1h() { coordinator?.muteForOneHour() }
    @objc private func handleMuteNext() { coordinator?.muteUntilNextPrayer() }
    @objc private func handleMuteForever() { coordinator?.muteIndefinitely() }
    @objc private func handleUnmute() { coordinator?.unmute() }
    @objc private func handleOpenSettings() { coordinator?.openSettings() }
    @objc private func handleOpenAbout() { coordinator?.openAbout() }
    @objc private func handleQuit() { NSApp.terminate(nil) }

    @objc private func handleSelectSize(_ sender: NSMenuItem) {
        let all = PillSize.allCases
        if sender.tag >= 0 && sender.tag < all.count {
            coordinator?.setPillSize(all[sender.tag])
        }
    }
}
