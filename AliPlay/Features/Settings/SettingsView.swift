import SwiftUI

struct SettingsView: View {
    @Bindable var settings: AppSettings
    @Bindable var coordinator: AppCoordinator
    @Environment(\.dismiss) private var dismiss

    @State private var isConfirmingClear = false
    @State private var didClearHistory = false

    var body: some View {
        NavigationStack {
            List {
                // Exactly six settings items per specification
                Section {
                    Toggle(isOn: $settings.resumePlayback) {
                        Label("settings.resumePlayback", systemImage: "arrow.counterclockwise.circle")
                    }
                    .accessibilityIdentifier("settings.resumePlaybackToggle")

                    Toggle(isOn: $settings.autoplayNext) {
                        Label("settings.autoplayNext", systemImage: "forward.end.circle")
                    }
                    .accessibilityIdentifier("settings.autoplayNextToggle")

                    Toggle(isOn: $settings.backgroundAudio) {
                        Label("settings.backgroundAudio", systemImage: "waveform")
                    }
                    .accessibilityIdentifier("settings.backgroundAudioToggle")

                    Picker(selection: $settings.defaultPlaybackSpeed) {
                        ForEach(PlaybackSpeed.allCases) { speed in
                            Text(speed.formattedLabel)
                                .monospacedDigit()
                                .tag(speed)
                        }
                    } label: {
                        Label("settings.defaultSpeed", systemImage: "gauge.with.needle")
                    }
                    .accessibilityIdentifier("settings.defaultSpeedPicker")

                    Picker(selection: $settings.subtitleSize) {
                        ForEach(SubtitleSize.allCases) { size in
                            Text(size.localizedTitle)
                                .tag(size)
                        }
                    } label: {
                        Label("settings.subtitleSize", systemImage: "textformat.size")
                    }
                    .accessibilityIdentifier("settings.subtitleSizePicker")

                    Button(role: .destructive) {
                        isConfirmingClear = true
                    } label: {
                        Label("settings.clearHistory", systemImage: "trash")
                    }
                    .accessibilityIdentifier("settings.clearHistoryButton")
                } header: {
                    Text("settings.section.playback")
                }

                Section {
                    NavigationLink {
                        DefaultPlayerGuideView()
                    } label: {
                        Label("settings.setAsDefault", systemImage: "folder.badge.gearshape")
                    }
                    .accessibilityIdentifier("settings.defaultPlayerLink")

                    NavigationLink {
                        AboutView()
                    } label: {
                        Label("settings.about", systemImage: "info.circle")
                    }
                    .accessibilityIdentifier("settings.aboutLink")

                    NavigationLink {
                        LicensesView()
                    } label: {
                        Label("settings.licenses", systemImage: "doc.text")
                    }
                    .accessibilityIdentifier("settings.licensesLink")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(Text("settings.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "common.done")) {
                        dismiss()
                    }
                    .accessibilityIdentifier("settings.doneButton")
                }
            }
            .confirmationDialog(
                Text("settings.clearConfirm.title"),
                isPresented: $isConfirmingClear,
                titleVisibility: .visible
            ) {
                Button(String(localized: "settings.clearConfirm.action"), role: .destructive) {
                    coordinator.clearHistoryAndCaches()
                    didClearHistory = true
                }
                Button(String(localized: "common.cancel"), role: .cancel) {}
            } message: {
                Text("settings.clearConfirm.message")
            }
            .alert(
                Text("settings.clearSuccess.title"),
                isPresented: $didClearHistory,
                actions: {
                    Button(String(localized: "common.ok"), role: .cancel) {}
                },
                message: {
                    Text("settings.clearSuccess.message")
                }
            )
        }
    }
}

extension SubtitleSize {
    var localizedTitle: LocalizedStringKey {
        switch self {
        case .small: "subtitle.size.small"
        case .medium: "subtitle.size.medium"
        case .large: "subtitle.size.large"
        }
    }
}
