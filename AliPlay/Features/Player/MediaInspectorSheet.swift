import SwiftUI

/// Native File Inspector sheet opened from Player Top Bar -> More -> Info.
/// Surfaces verified container, codec, HDR, engine, and in-place file access details without cluttering the HUD.
struct MediaInspectorSheet: View {
    let session: PlaybackSessionController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    detailRow(titleKey: "inspector.fileName", value: session.activeFileName)
                    detailRow(titleKey: "inspector.format", value: session.activeFileExtension.uppercased())
                    detailRow(
                        titleKey: "inspector.size",
                        value: MediaMetadataFormatter.formattedFileSize(session.fileSizeBytes)
                    )
                    if let resolution = session.verifiedResolution {
                        detailRow(titleKey: "inspector.resolution", value: resolution)
                    }
                    if let hdr = session.verifiedHDR.badgeText {
                        detailRow(titleKey: "inspector.hdr", value: hdr)
                    }
                    if let codec = session.videoCodecSummary {
                        detailRow(titleKey: "inspector.videoCodec", value: codec)
                    }
                    detailRow(titleKey: "inspector.engine", value: session.engineKind.displayName)
                    detailRow(
                        titleKey: "inspector.accessMode",
                        value: session.isInPlaceAccess
                            ? String(localized: "inspector.inPlace")
                            : String(localized: "inspector.inbox")
                    )
                } header: {
                    Text("inspector.section.details")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(Text("inspector.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "common.done")) {
                        dismiss()
                    }
                    .accessibilityIdentifier("inspector.doneButton")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func detailRow(titleKey: LocalizedStringKey, value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text(titleKey)
                    .foregroundStyle(.primary)
                Spacer(minLength: AliPlayDesign.Spacing.medium)
                Text(value.isEmpty ? "—" : value)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
            }
            VStack(alignment: .leading, spacing: AliPlayDesign.Spacing.xSmall) {
                Text(titleKey)
                    .foregroundStyle(.primary)
                Text(value.isEmpty ? "—" : value)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
    }
}
