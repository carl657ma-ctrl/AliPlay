import SwiftUI

/// Single unified native sheet with exactly four sections: Audio, Subtitles, Chapters, and Speed.
struct TrackSelectionSheet: View {
    @Bindable var session: PlaybackSessionController
    @Environment(\.dismiss) private var dismiss
    @State private var isImportingSubtitle = false

    var body: some View {
        NavigationStack {
            List {
                audioSection
                subtitlesSection
                chaptersSection
                speedSection
            }
            .listStyle(.insetGrouped)
            .navigationTitle(Text("tracks.sheetTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "common.done")) {
                        dismiss()
                    }
                    .accessibilityIdentifier("tracks.doneButton")
                }
            }
            .fileImporter(
                isPresented: $isImportingSubtitle,
                allowedContentTypes: MediaFormatRegistry.supportedSubtitleContentTypes,
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case let .success(urls):
                    if let first = urls.first {
                        session.attachExternalSubtitle(url: first)
                    }
                case let .failure(error):
                    session.subtitleErrorMessage = error.localizedDescription
                }
            }
            .alert(
                Text("error.title"),
                isPresented: Binding(
                    get: { session.subtitleErrorMessage != nil },
                    set: { if !$0 { session.subtitleErrorMessage = nil } }
                ),
                actions: {
                    Button(String(localized: "common.ok"), role: .cancel) {
                        session.subtitleErrorMessage = nil
                    }
                },
                message: {
                    Text(session.subtitleErrorMessage ?? "")
                }
            )
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - 1. Audio

    private var audioSection: some View {
        Section {
            if session.audioTracks.isEmpty {
                Text("tracks.noAudioTracks")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(session.audioTracks) { track in
                    let isSelected = session.selectedAudioTrackID == track.id
                    Button {
                        session.selectAudioTrack(id: track.id)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(audioTitle(for: track))
                                    .foregroundStyle(.primary)
                                if let detail = audioSubtitle(for: track) {
                                    Text(detail)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityIdentifier("tracks.audio.\(track.index)")
                }
            }
        } header: {
            Text("tracks.section.audio")
        }
    }

    // MARK: - 2. Subtitles

    private var subtitlesSection: some View {
        let isSubtitlesOff = session.selectedSubtitleTrackID == nil
        return Section {
            Button {
                session.selectSubtitleTrack(id: nil)
            } label: {
                HStack {
                    Text("tracks.subtitlesOff")
                        .foregroundStyle(.primary)
                    Spacer()
                    if isSubtitlesOff {
                        Image(systemName: "checkmark")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                            .accessibilityHidden(true)
                    }
                }
            }
            .accessibilityAddTraits(isSubtitlesOff ? .isSelected : [])
            .accessibilityIdentifier("tracks.subtitlesOff")

            ForEach(session.subtitleTracks) { track in
                let isSelected = session.selectedSubtitleTrackID == track.id
                Button {
                    session.selectSubtitleTrack(id: track.id)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(subtitleTitle(for: track))
                                .foregroundStyle(.primary)
                            if let detail = subtitleDetail(for: track) {
                                Text(detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                                .accessibilityHidden(true)
                        }
                    }
                }
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("tracks.subtitle.\(track.index)")
            }

            Button {
                isImportingSubtitle = true
            } label: {
                Label("tracks.addExternalSubtitle", systemImage: "plus.circle")
            }
            .accessibilityIdentifier("tracks.addExternalSubtitleButton")

            if session.capabilities.supportsSubtitleDelay {
                ViewThatFits(in: .horizontal) {
                    HStack {
                        Text("tracks.subtitleDelay")
                        Spacer()
                        subtitleDelayControls
                    }
                    VStack(alignment: .leading, spacing: AliPlayDesign.Spacing.xSmall) {
                        Text("tracks.subtitleDelay")
                        HStack {
                            Spacer()
                            subtitleDelayControls
                        }
                    }
                }
                .accessibilityIdentifier("tracks.subtitleDelayRow")
            }

            if session.capabilities.supportsSubtitleStyling {
                Picker(selection: $session.subtitleSize) {
                    ForEach(SubtitleSize.allCases) { size in
                        Text(size.localizedTitle).tag(size)
                    }
                } label: {
                    Text("settings.subtitleSize")
                }
                .accessibilityIdentifier("tracks.subtitleSizePicker")

                Toggle(isOn: $session.subtitleBackgroundEnabled) {
                    Text("tracks.subtitleBackground")
                }
                .accessibilityIdentifier("tracks.subtitleBackgroundToggle")
            }
        } header: {
            Text("tracks.section.subtitles")
        }
    }

    @ViewBuilder
    private var subtitleDelayControls: some View {
        Text(PlaybackTimeFormatter.formatSubtitleDelay(session.subtitleDelay))
            .monospacedDigit()
            .foregroundStyle(.secondary)
        Stepper(
            "",
            value: $session.subtitleDelay,
            in: -30...30,
            step: 0.25
        )
        .labelsHidden()
        .accessibilityLabel(Text("tracks.subtitleDelay"))
    }

    // MARK: - 3. Chapters

    private var chaptersSection: some View {
        Section {
            if session.chapters.isEmpty {
                Text("tracks.noChapters")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(session.chapters) { chapter in
                    Button {
                        HapticFeedback.selection()
                        Task {
                            await session.seek(to: chapter.startTime, accurate: true)
                            dismiss()
                        }
                    } label: {
                        HStack {
                            Text(chapter.title)
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                            Spacer()
                            Text(PlaybackTimeFormatter.format(chapter.startTime))
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("tracks.chapter.\(chapter.id)")
                }
            }
        } header: {
            Text("tracks.section.chapters")
        }
    }

    // MARK: - 4. Speed

    private var speedSection: some View {
        Section {
            ForEach(PlaybackSpeed.allCases) { speed in
                let isSelected = session.playbackSpeed == speed
                Button {
                    session.setSpeed(speed)
                } label: {
                    HStack {
                        Text(speed.formattedLabel)
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                        Spacer()
                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                                .accessibilityHidden(true)
                        }
                    }
                }
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("tracks.speed.\(speed.rawValue)")
            }
        } header: {
            Text("tracks.section.speed")
        }
    }

    // MARK: - Label Formatters

    private func audioTitle(for track: AudioTrack) -> String {
        if let title = track.title, !title.isEmpty {
            return title
        }
        if let code = track.languageCode,
           let localized = Locale.current.localizedString(forIdentifier: code) {
            return localized.capitalized
        }
        return String(localized: "tracks.audioNumber \(track.index + 1)")
    }

    private func audioSubtitle(for track: AudioTrack) -> String? {
        var parts: [String] = []
        if let code = track.languageCode,
           let localized = Locale.current.localizedString(forIdentifier: code),
           localized.caseInsensitiveCompare(track.title ?? "") != .orderedSame {
            parts.append(localized.capitalized)
        }
        if let codec = track.codec { parts.append(codec) }
        if let channels = track.channelLayout { parts.append(channels) }
        return parts.isEmpty ? nil : parts.joined(separator: " • ")
    }

    private func subtitleTitle(for track: SubtitleTrack) -> String {
        if let title = track.title, !title.isEmpty {
            return title
        }
        if let code = track.languageCode,
           let localized = Locale.current.localizedString(forIdentifier: code) {
            return localized.capitalized
        }
        return String(localized: "tracks.subtitleNumber \(track.index + 1)")
    }

    private func subtitleDetail(for track: SubtitleTrack) -> String? {
        var parts: [String] = []
        if track.isExternal { parts.append(String(localized: "tracks.externalBadge")) }
        if track.isForced { parts.append(String(localized: "tracks.forcedBadge")) }
        if let codec = track.codec { parts.append(codec) }
        return parts.isEmpty ? nil : parts.joined(separator: " • ")
    }
}
