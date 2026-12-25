import SwiftUI
import UIKit

/// Sort options for Home screen Recents / Continue Watching.
public enum RecentsSortOrder: String, CaseIterable, Identifiable, Sendable {
    case recent
    case name

    public var id: String { rawValue }

    var localizedTitle: LocalizedStringKey {
        switch self {
        case .recent: "home.sort.recent"
        case .name: "home.sort.name"
        }
    }
}

/// Display layouts for Home screen Recents (both non-glass semantic surfaces per DESIGN.md).
public enum RecentsLayoutMode: String, CaseIterable, Identifiable, Sendable {
    case grid
    case list

    public var id: String { rawValue }
}

/// Pure testable filtering and natural sorting helper for Recents.
public enum RecentsFilter: Sendable {
    public static func apply(
        records: [PlaybackRecord],
        query: String,
        sortOrder: RecentsSortOrder
    ) -> [PlaybackRecord] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered: [PlaybackRecord]
        if trimmed.isEmpty {
            filtered = records
        } else {
            filtered = records.filter { record in
                record.displayTitle.localizedStandardContains(trimmed)
                    || record.fileName.localizedStandardContains(trimmed)
                    || record.fileExtension.localizedStandardContains(trimmed)
            }
        }

        switch sortOrder {
        case .recent:
            return filtered.sorted { $0.lastPlayedAt > $1.lastPlayedAt }
        case .name:
            return filtered.sorted {
                $0.displayTitle.localizedStandardCompare($1.displayTitle) == .orderedAscending
            }
        }
    }
}

/// Elegant 16:9 Recents / Continue Watching card using clean solid semantic surfaces (never glass-on-content).
struct RecentVideoCardView: View {
    let record: PlaybackRecord
    let resolveURL: () -> URL?

    @State private var thumbnailImage: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: AliPlayDesign.Spacing.small) {
            thumbnailArtwork

            VStack(alignment: .leading, spacing: AliPlayDesign.Spacing.xSmall) {
                Text(record.displayTitle)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                metadataRow
            }
            .padding(.horizontal, AliPlayDesign.Spacing.medium)
            .padding(.bottom, AliPlayDesign.Spacing.medium)
        }
        .background(
            RoundedRectangle(cornerRadius: AliPlayDesign.Radius.card, style: .continuous)
                .fill(Color(.secondarySystemBackground))
        )
        .clipShape(RoundedRectangle(cornerRadius: AliPlayDesign.Radius.card, style: .continuous))
        .task(id: record.id) {
            await loadThumbnail()
        }
    }

    private var thumbnailArtwork: some View {
        Color.clear
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .overlay {
                if let thumbnailImage {
                    Image(uiImage: thumbnailImage)
                        .resizable()
                        .scaledToFill()
                } else {
                    ZStack {
                        LinearGradient(
                            colors: [
                                Color(red: 0.08, green: 0.14, blue: 0.24),
                                Color(red: 0.05, green: 0.07, blue: 0.12),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: 36, weight: .light))
                            .foregroundStyle(.white.opacity(0.65))
                            .accessibilityHidden(true)
                    }
                }
            }
            .clipped()
            .overlay(alignment: .topTrailing) {
                if record.isWatched {
                    Label("home.badge.watched", systemImage: "checkmark.circle.fill")
                        .labelStyle(.iconOnly)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(6)
                        .background(Circle().fill(Color.black.opacity(0.65)))
                        .padding(AliPlayDesign.Spacing.small)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if record.duration > 0 {
                    Text(PlaybackTimeFormatter.format(record.duration))
                        .font(.caption2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.black.opacity(0.74))
                        )
                        .padding(AliPlayDesign.Spacing.small)
                }
            }
            .overlay(alignment: .bottom) {
                if record.progressFraction > 0 && !record.isWatched {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Rectangle()
                                .fill(Color.white.opacity(0.28))
                            Rectangle()
                                .fill(Color.accentColor)
                                .frame(width: geo.size.width * record.progressFraction)
                        }
                    }
                    .frame(height: 4)
                }
            }
    }

    private var metadataRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: AliPlayDesign.Spacing.xSmall) {
                badgesGroup
                Spacer(minLength: AliPlayDesign.Spacing.xSmall)
                remainingLabel
            }

            VStack(alignment: .leading, spacing: AliPlayDesign.Spacing.xSmall) {
                HStack(spacing: AliPlayDesign.Spacing.xSmall) {
                    badgesGroup
                }
                remainingLabel
            }
        }
    }

    @ViewBuilder
    private var badgesGroup: some View {
        if let resolution = record.verifiedResolution {
            metadataPill(resolution, accent: false)
        }
        if let hdr = record.verifiedHDR.badgeText {
            metadataPill(hdr, accent: true)
        }
        if !record.fileExtension.isEmpty {
            metadataPill(record.fileExtension.uppercased(), accent: false)
        }
    }

    @ViewBuilder
    private var remainingLabel: some View {
        if record.progressFraction > 0 && !record.isWatched && record.duration > 0 {
            let remaining = max(0, record.duration - record.lastPosition)
            Text("home.card.remaining \(PlaybackTimeFormatter.format(remaining))")
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private func metadataPill(_ text: String, accent: Bool) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(accent ? Color.accentColor : Color.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color(.tertiarySystemFill))
            )
    }

    private func loadThumbnail() async {
        let url = resolveURL()
        let preferredTime = record.lastPosition >= 3 ? record.lastPosition : max(record.duration * 0.12, 2.0)
        if let data = await ThumbnailCache.shared.thumbnailData(
            for: record.id,
            url: url,
            preferredTime: preferredTime
        ), !Task.isCancelled, let decoded = UIImage(data: data) {
            thumbnailImage = decoded
        }
    }
}

/// Compact clean List row variant for Recents with a 16:9 thumbnail preview.
struct RecentVideoRowView: View {
    let record: PlaybackRecord
    let resolveURL: () -> URL?

    @State private var thumbnailImage: UIImage?

    var body: some View {
        HStack(spacing: AliPlayDesign.Spacing.medium) {
            Color.clear
                .frame(width: 112, height: 63)
                .overlay {
                    if let thumbnailImage {
                        Image(uiImage: thumbnailImage)
                            .resizable()
                            .scaledToFill()
                    } else {
                        ZStack {
                            Color(red: 0.08, green: 0.14, blue: 0.24)
                            Image(systemName: "play.fill")
                                .font(.callout)
                                .foregroundStyle(.white.opacity(0.75))
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: AliPlayDesign.Radius.badge, style: .continuous))
                .overlay(alignment: .bottom) {
                    if record.progressFraction > 0 && !record.isWatched {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Rectangle().fill(Color.white.opacity(0.28))
                                Rectangle()
                                    .fill(Color.accentColor)
                                    .frame(width: geo.size.width * record.progressFraction)
                            }
                        }
                        .frame(height: 3)
                        .clipShape(RoundedRectangle(cornerRadius: 2))
                    }
                }

            VStack(alignment: .leading, spacing: AliPlayDesign.Spacing.xSmall) {
                Text(record.displayTitle)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                HStack(spacing: AliPlayDesign.Spacing.xSmall) {
                    if record.duration > 0 {
                        Text(PlaybackTimeFormatter.format(record.duration))
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    if let res = record.verifiedResolution {
                        Text("• \(res)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    if let hdr = record.verifiedHDR.badgeText {
                        Text("• \(hdr)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                }
            }

            Spacer(minLength: AliPlayDesign.Spacing.xSmall)

            if record.isWatched {
                Image(systemName: "checkmark.circle.fill")
                    .font(.body)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityLabel(Text("home.badge.watched"))
            }
        }
        .padding(AliPlayDesign.Spacing.medium)
        .background(
            RoundedRectangle(cornerRadius: AliPlayDesign.Radius.card, style: .continuous)
                .fill(Color(.secondarySystemBackground))
        )
        .task(id: record.id) {
            let url = resolveURL()
            let preferredTime = record.lastPosition >= 3 ? record.lastPosition : max(record.duration * 0.12, 2.0)
            if let data = await ThumbnailCache.shared.thumbnailData(
                for: record.id,
                url: url,
                preferredTime: preferredTime
            ), !Task.isCancelled, let decoded = UIImage(data: data) {
                thumbnailImage = decoded
            }
        }
    }
}
