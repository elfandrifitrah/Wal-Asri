import ShalatCore
import SwiftUI

/// 3 friendly setup steps — one clear question per screen, zero technical jargon.
struct OnboardingView: View {
    let coordinator: AppCoordinator
    let onFinish: () -> Void

    @State private var step = 1
    @State private var draft: AppSettings
    @State private var cityQuery = ""
    @State private var isLocating = false
    @State private var locationNote: String?
    @State private var notificationsRequested = false

    @StateObject private var citySearch = CitySearchService()
    @State private var locationService: LocationService?

    init(coordinator: AppCoordinator, onFinish: @escaping () -> Void) {
        self.coordinator = coordinator
        self.onFinish = onFinish
        self._draft = State(initialValue: coordinator.settings)
    }

    var body: some View {
        VStack(spacing: 18) {
            // Step dots
            HStack(spacing: 8) {
                ForEach(1...3, id: \.self) { idx in
                    Capsule()
                        .fill(idx == step ? Color.accentColor : Color.secondary.opacity(0.25))
                        .frame(width: idx == step ? 24 : 8, height: 8)
                }
            }
            .padding(.top, 16)

            Group {
                if step == 1 {
                    step1Location
                } else if step == 2 {
                    step2Reminders
                } else {
                    step3Tour
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 24)

            Divider()

            HStack {
                if step > 1 {
                    Button(L10n.tr("onboarding.back")) {
                        step -= 1
                    }
                    .controlSize(.large)
                }
                Spacer()
                if step < 3 {
                    Button(L10n.tr("onboarding.next")) {
                        step += 1
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                } else {
                    Button(L10n.tr("onboarding.finish")) {
                        draft.hasCompletedOnboarding = true
                        coordinator.applySettings(draft)
                        onFinish()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
        .frame(width: 460, height: 470)
        .onDisappear {
            citySearch.teardown()
            locationService?.cancel()
            locationService = nil
        }
    }

    private var step1Location: some View {
        VStack(spacing: 14) {
            Image(systemName: "mappin.circle.fill")
                .font(.system(size: 46))
                .foregroundStyle(.orange)

            Text(L10n.tr("onboarding.step1.title"))
                .font(.system(.title, design: .rounded).bold())

            Text(L10n.tr("onboarding.step1.subtitle"))
                .font(.system(.body, design: .rounded))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            HStack {
                Button {
                    locateNow()
                } label: {
                    Label(
                        isLocating ? L10n.tr("settings.locating") : L10n.tr("settings.use_my_location"),
                        systemImage: "location.fill"
                    )
                }
                .controlSize(.large)
                .disabled(isLocating)

                Text("·  \(draft.location.displayLabel)")
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .lineLimit(1)
            }

            if let locationNote {
                Text(locationNote)
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
            }

            TextField(L10n.tr("settings.search_city"), text: $cityQuery)
                .textFieldStyle(.roundedBorder)
                .onChange(of: cityQuery) { _, val in
                    citySearch.updateQuery(val)
                }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(citySearch.results.prefix(8)) { item in
                        Button {
                            Task {
                                if let resolved = await citySearch.resolve(item) {
                                    draft.location = resolved
                                    locationNote = nil
                                }
                            }
                        } label: {
                            HStack {
                                Text(item.title)
                                    .font(.system(.body, design: .rounded).weight(.medium))
                                if !item.subtitle.isEmpty {
                                    Text(item.subtitle)
                                        .font(.system(.caption, design: .rounded))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if draft.location.cityName == item.title {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.green)
                                }
                            }
                            .padding(.vertical, 5)
                            .padding(.horizontal, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxHeight: 115)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private var step2Reminders: some View {
        VStack(spacing: 16) {
            Image(systemName: "bell.badge.fill")
                .font(.system(size: 46))
                .foregroundStyle(.orange)

            Text(L10n.tr("onboarding.step2.title"))
                .font(.system(.title, design: .rounded).bold())

            Text(L10n.tr("onboarding.step2.subtitle"))
                .font(.system(.body, design: .rounded))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            HStack(spacing: 14) {
                alertTile(
                    title: L10n.tr("settings.sound_chime"),
                    symbol: "bell.fill",
                    selected: draft.alertStyle == .chime
                ) {
                    draft.alertStyle = .chime
                    coordinator.chimePlayer.play()
                }

                alertTile(
                    title: L10n.tr("settings.sound_silent"),
                    symbol: "sparkles",
                    selected: draft.alertStyle == .silentGlow
                ) {
                    draft.alertStyle = .silentGlow
                }
            }

            VStack(spacing: 8) {
                Text(L10n.tr("onboarding.step2.notif_note"))
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                Button(L10n.tr("onboarding.step2.allow_notif")) {
                    Task {
                        _ = await coordinator.notificationScheduler.requestAuthorization()
                        notificationsRequested = true
                    }
                }
                .disabled(notificationsRequested)
            }
            .padding(.top, 6)
        }
    }

    private var step3Tour: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 46))
                .foregroundStyle(.green)

            Text(L10n.tr("onboarding.step3.title"))
                .font(.system(.title, design: .rounded).bold())

            VStack(alignment: .leading, spacing: 12) {
                tourRow(symbol: "sun.haze.fill", color: .orange, text: L10n.tr("onboarding.step3.hint1"))
                tourRow(symbol: "play.circle.fill", color: .green, text: L10n.tr("onboarding.step3.hint2"))
                tourRow(symbol: "rectangle.expand.vertical", color: .blue, text: L10n.tr("onboarding.step3.hint3"))
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))

            // Explicit opt-in per App Store Guideline 2.4.5 (unchecked by default)
            Toggle(L10n.tr("settings.open_at_login"), isOn: $draft.launchAtLogin)
                .font(.system(.subheadline, design: .rounded))

            Text(L10n.tr("settings.disclaimer"))
                .font(.system(.caption2, design: .rounded))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private func alertTile(title: String, symbol: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 28))
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                Text(title)
                    .font(.system(.headline, design: .rounded))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 112)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(selected ? Color.accentColor.opacity(0.14) : Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(selected ? Color.accentColor : Color.secondary.opacity(0.2), lineWidth: selected ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func tourRow(symbol: String, color: Color, text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 20))
                .foregroundStyle(color)
                .frame(width: 26)
            Text(text)
                .font(.system(.body, design: .rounded))
        }
    }

    private func locateNow() {
        isLocating = true
        locationNote = nil
        let svc = LocationService()
        locationService = svc
        svc.requestCurrentLocation { result in
            isLocating = false
            locationService = nil
            switch result {
            case .success(let loc):
                draft.location = loc
            case .denied, .failed:
                locationNote = L10n.tr("settings.location_denied")
            }
        }
    }
}
