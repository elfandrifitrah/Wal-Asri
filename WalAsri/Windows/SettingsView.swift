import ShalatCore
import SwiftUI

struct SettingsView: View {
    let coordinator: AppCoordinator

    @State private var draft: AppSettings
    @State private var showCityPicker = false
    @State private var cityQuery = ""
    @State private var locationMessage: String?
    @State private var isLocating = false
    @State private var showAdvanced = false

    @StateObject private var citySearch = CitySearchService()
    @State private var locationService: LocationService?

    init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
        self._draft = State(initialValue: coordinator.settings)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // 1. Location
                settingCard {
                    HStack {
                        sectionHeader(L10n.tr("settings.location"), symbol: "mappin.and.ellipse", color: WaqtuStyle.accent)
                        Spacer()
                        Text(draft.location.displayLabel)
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                            .foregroundStyle(WaqtuStyle.secondaryText)
                    }

                    HStack(spacing: 10) {
                        Button {
                            requestCurrentLocation()
                        } label: {
                            Label(
                                isLocating ? L10n.tr("settings.locating") : L10n.tr("settings.use_my_location"),
                                systemImage: "location.fill"
                            )
                        }
                        .disabled(isLocating)

                        Button(showCityPicker ? L10n.tr("pill.close") : L10n.tr("settings.search_city")) {
                            showCityPicker.toggle()
                        }
                    }

                    if let locationMessage {
                        Text(locationMessage)
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(.orange)
                    }

                    if showCityPicker {
                        VStack(alignment: .leading, spacing: 8) {
                            TextField(L10n.tr("settings.search_city"), text: $cityQuery)
                                .textFieldStyle(.roundedBorder)
                                .onChange(of: cityQuery) { _, newVal in
                                    citySearch.updateQuery(newVal)
                                }

                            ScrollView {
                                LazyVStack(alignment: .leading, spacing: 4) {
                                    ForEach(citySearch.results) { item in
                                        Button {
                                            selectCity(item)
                                        } label: {
                                            HStack {
                                                VStack(alignment: .leading, spacing: 1) {
                                                    Text(item.title)
                                                        .font(.system(.body, design: .rounded).weight(.medium))
                                                    if !item.subtitle.isEmpty {
                                                        Text(item.subtitle)
                                                            .font(.system(.caption, design: .rounded))
                                                            .foregroundStyle(.secondary)
                                                    }
                                                }
                                                Spacer()
                                            }
                                            .padding(.vertical, 4)
                                            .padding(.horizontal, 6)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .frame(maxHeight: 140)
                        }
                        .padding(.top, 4)
                    }
                }

                // 2. Reminder Sound
                settingCard {
                    HStack {
                        sectionHeader(L10n.tr("settings.sound"), symbol: "bell.fill", color: Color(red: 0.957, green: 0.247, blue: 0.369))
                        Spacer()
                        Button(L10n.tr("settings.preview_alert")) {
                            coordinator.previewPrayerAlert()
                        }
                        .controlSize(.small)

                        Button(L10n.tr("settings.test_chime")) {
                            coordinator.chimePlayer.play()
                        }
                        .controlSize(.small)
                    }

                    Picker("", selection: $draft.alertStyle) {
                        Text(L10n.tr("settings.sound_chime")).tag(AlertStyle.chime)
                        Text(L10n.tr("settings.sound_silent")).tag(AlertStyle.silentGlow)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                // 3. Remind Me Before
                settingCard {
                    sectionHeader(L10n.tr("settings.remind_before"), symbol: "clock.badge.checkmark", color: Color(red: 0.984, green: 0.749, blue: 0.141))

                    Picker(L10n.tr("settings.remind_before"), selection: $draft.preReminderMinutes) {
                        Text(L10n.tr("settings.off")).tag(0)
                        ForEach([5, 10, 15, 30], id: \.self) { m in
                            Text(L10n.tr("settings.minutes_short", m)).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    HStack {
                        Text(L10n.tr("settings.jumuah_before"))
                            .font(.system(.subheadline, design: .rounded))
                        Spacer()
                        Picker("", selection: $draft.jumuahPreReminderMinutes) {
                            Text(L10n.tr("settings.off")).tag(0)
                            ForEach([15, 30, 45, 60], id: \.self) { m in
                                Text(L10n.tr("settings.minutes_short", m)).tag(m)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 110)
                    }
                }

                // 4. Focus Length
                settingCard {
                    sectionHeader(L10n.tr("settings.focus_length"), symbol: "timer", color: WaqtuStyle.emerald)

                    Picker("", selection: Binding(
                        get: { draft.focusPreset },
                        set: { preset in
                            draft.applyFocusPreset(preset)
                        }
                    )) {
                        Text("25 / 5").tag(FocusPreset.classic25_5)
                        Text("50 / 10").tag(FocusPreset.deep50_10)
                        Text(L10n.tr("settings.focus_custom")).tag(FocusPreset.custom)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    if draft.focusPreset == .custom {
                        HStack(spacing: 16) {
                            Stepper("\(L10n.tr("settings.focus_minutes")): \(draft.focusMinutes)", value: $draft.focusMinutes, in: 1...180)
                            Stepper("\(L10n.tr("settings.rest_minutes")): \(draft.shortRestMinutes)", value: $draft.shortRestMinutes, in: 1...60)
                        }
                        .font(.system(.subheadline, design: .rounded))
                        Stepper("\(L10n.tr("settings.long_rest_minutes")): \(draft.longRestMinutes)", value: $draft.longRestMinutes, in: 5...90)
                            .font(.system(.subheadline, design: .rounded))
                    }

                    Toggle(L10n.tr("settings.smart_guard"), isOn: $draft.smartShalatGuardEnabled)
                        .font(.system(.subheadline, design: .rounded))
                }

                // 5. Size & Readability
                settingCard {
                    sectionHeader(L10n.tr("settings.size"), symbol: "textformat.size", color: Color(red: 0.655, green: 0.545, blue: 0.980))

                    Picker("", selection: $draft.pillSize) {
                        Text(L10n.tr("size.small")).tag(PillSize.small)
                        Text(L10n.tr("size.medium")).tag(PillSize.medium)
                        Text(L10n.tr("size.large")).tag(PillSize.large)
                        Text(L10n.tr("size.xlarge")).tag(PillSize.extraLarge)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    Toggle(L10n.tr("settings.solid_bg"), isOn: $draft.solidBackground)
                        .font(.system(.subheadline, design: .rounded))

                    HStack {
                        Text(L10n.tr("settings.opacity"))
                            .font(.system(.subheadline, design: .rounded))
                        Slider(value: $draft.pillOpacity, in: 0.30...1.0)
                        Text("\(Int((draft.pillOpacity * 100).rounded()))%")
                            .font(.system(.caption, design: .rounded).monospacedDigit())
                            .frame(width: 38, alignment: .trailing)
                    }
                }

                // Folded Advanced section (all technical prayer & system options live here)
                DisclosureGroup(L10n.tr("settings.advanced"), isExpanded: $showAdvanced) {
                    VStack(alignment: .leading, spacing: 14) {
                        Picker(L10n.tr("settings.calc_method"), selection: $draft.calculationPreset) {
                            ForEach(CalculationPreset.allCases) { preset in
                                Text(preset.displayName).tag(preset)
                            }
                        }

                        Picker(L10n.tr("settings.asr_school"), selection: $draft.asrSchool) {
                            Text(L10n.tr("settings.asr_shafii")).tag(AsrSchool.shafii)
                            Text(L10n.tr("settings.asr_hanafi")).tag(AsrSchool.hanafi)
                        }

                        Picker(L10n.tr("settings.high_lat"), selection: $draft.highLatitudeRule) {
                            Text(L10n.tr("settings.high_lat_auto")).tag(HighLatRule.automatic)
                            Text(L10n.tr("settings.high_lat_mid")).tag(HighLatRule.middleOfTheNight)
                            Text(L10n.tr("settings.high_lat_seventh")).tag(HighLatRule.seventhOfTheNight)
                            Text(L10n.tr("settings.high_lat_angle")).tag(HighLatRule.twilightAngle)
                        }

                        Divider()

                        Text(L10n.tr("settings.optional_times"))
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        HStack(spacing: 16) {
                            Toggle(L10n.prayerName(.imsak), isOn: $draft.showImsak)
                            Toggle(L10n.prayerName(.sunrise), isOn: $draft.showSunrise)
                            Toggle(L10n.prayerName(.dhuha), isOn: $draft.showDhuha)
                        }

                        Divider()

                        Text(L10n.tr("settings.minute_offsets"))
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                            offsetStepper(L10n.prayerName(.fajr), value: $draft.minuteOffsets.fajr)
                            offsetStepper(L10n.prayerName(.sunrise), value: $draft.minuteOffsets.sunrise)
                            offsetStepper(L10n.prayerName(.dhuhr), value: $draft.minuteOffsets.dhuhr)
                            offsetStepper(L10n.prayerName(.asr), value: $draft.minuteOffsets.asr)
                            offsetStepper(L10n.prayerName(.maghrib), value: $draft.minuteOffsets.maghrib)
                            offsetStepper(L10n.prayerName(.isha), value: $draft.minuteOffsets.isha)
                        }

                        Divider()

                        Picker(L10n.tr("settings.time_format"), selection: $draft.timeFormat) {
                            Text(L10n.tr("settings.time_system")).tag(TimeFormatPreference.system)
                            Text(L10n.tr("settings.time_24")).tag(TimeFormatPreference.hour24)
                            Text(L10n.tr("settings.time_12")).tag(TimeFormatPreference.hour12)
                        }

                        Picker(L10n.tr("settings.pin_mode"), selection: $draft.pinMode) {
                            Text(L10n.tr("menu.pin_top")).tag(WindowPinMode.alwaysOnTop)
                            Text(L10n.tr("menu.pin_desktop")).tag(WindowPinMode.pinnedToDesktop)
                            Text(L10n.tr("menu.hide_pill")).tag(WindowPinMode.hiddenToMenuBar)
                        }

                        Toggle(L10n.tr("settings.show_dock_icon"), isOn: $draft.showDockIcon)
                        Toggle(L10n.tr("settings.open_at_login"), isOn: $draft.launchAtLogin)
                    }
                    .padding(.top, 10)
                }
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(WaqtuStyle.primaryText)
                .darkGlassCard()

                Text(L10n.tr("settings.disclaimer"))
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(WaqtuStyle.secondaryText)
                    .padding(.horizontal, 4)

                // About Waqtu row (always reachable from Settings)
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.tr("app.full_name"))
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                            .foregroundStyle(WaqtuStyle.primaryText)
                        Text(L10n.tr("about.author"))
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(WaqtuStyle.secondaryText)
                    }
                    Spacer()
                    Button(L10n.tr("menu.about")) {
                        coordinator.openAbout()
                    }
                    .controlSize(.small)
                }
                .darkGlassCard()
            }
            .padding(18)
        }
        .background(WaqtuStyle.canvasGradient.ignoresSafeArea())
        .tint(WaqtuStyle.accent)
        .preferredColorScheme(.dark)
        .frame(width: 520, height: 620)
        .onChange(of: draft) { _, newValue in
            coordinator.applySettings(newValue)
        }
        .onDisappear {
            citySearch.teardown()
            locationService?.cancel()
            locationService = nil
        }
    }

    @ViewBuilder
    private func sectionHeader(_ title: String, symbol: String, color: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 24, height: 24)
                .background(color.opacity(0.20), in: Circle())
            Text(title)
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(WaqtuStyle.primaryText)
        }
    }

    @ViewBuilder
    private func settingCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            content()
        }
        .darkGlassCard()
    }

    private func offsetStepper(_ label: String, value: Binding<Int>) -> some View {
        HStack {
            Text(label)
                .font(.system(.caption, design: .rounded))
            Spacer()
            Stepper("\(value.wrappedValue >= 0 ? "+" : "")\(value.wrappedValue)m", value: value, in: -30...30)
                .font(.system(.caption, design: .rounded).monospacedDigit())
        }
    }

    private func requestCurrentLocation() {
        isLocating = true
        locationMessage = nil
        let svc = LocationService()
        locationService = svc
        svc.requestCurrentLocation { result in
            isLocating = false
            locationService = nil
            switch result {
            case .success(let loc):
                draft.location = loc
                showCityPicker = false
            case .denied:
                locationMessage = L10n.tr("settings.location_denied")
                showCityPicker = true
            case .failed:
                locationMessage = L10n.tr("settings.location_denied")
                showCityPicker = true
            }
        }
    }

    private func selectCity(_ item: CitySearchResult) {
        Task {
            if let loc = await citySearch.resolve(item) {
                draft.location = loc
                cityQuery = ""
                showCityPicker = false
                locationMessage = nil
            }
        }
    }
}
