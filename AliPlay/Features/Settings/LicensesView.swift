import SwiftUI

struct LicensesView: View {
    private struct DependencyLicense: Identifiable {
        let id: String
        let name: String
        let license: String
        let summaryKey: LocalizedStringKey
    }

    private let items: [DependencyLicense] = [
        DependencyLicense(
            id: "aliplay",
            name: "AliPlay",
            license: "MIT / LGPL-compatible",
            summaryKey: "licenses.aliplay.summary"
        ),
        DependencyLicense(
            id: "mpvkit",
            name: "MPVKit 1.1.1 (LGPL)",
            license: "LGPL-3.0",
            summaryKey: "licenses.mpvkit.summary"
        ),
        DependencyLicense(
            id: "libmpv",
            name: "mpv / libmpv (v0.42.0)",
            license: "LGPL-2.1+",
            summaryKey: "licenses.libmpv.summary"
        ),
        DependencyLicense(
            id: "ffmpeg",
            name: "FFmpeg (n9.1 LGPL build)",
            license: "LGPL-2.1+",
            summaryKey: "licenses.ffmpeg.summary"
        ),
        DependencyLicense(
            id: "subtitles",
            name: "libass, HarfBuzz, FriBidi, FreeType, libunibreak, uchardet",
            license: "ISC / MIT / LGPL-2.1 / FTL / MPL-1.1",
            summaryKey: "licenses.subtitles.summary"
        ),
        DependencyLicense(
            id: "rendering",
            name: "libplacebo, MoltenVK, shaderc, libdav1d, libdovi, libuavs3d, lcms2",
            license: "LGPL-2.1+ / Apache-2.0 / BSD-2-Clause / BSD-3-Clause / MIT",
            summaryKey: "licenses.rendering.summary"
        ),
        DependencyLicense(
            id: "media_crypto",
            name: "libbluray, OpenSSL, GnuTLS, Nettle, GMP",
            license: "LGPL-2.1+ / Apache-2.0 / LGPL-3.0",
            summaryKey: "licenses.mediaCrypto.summary"
        ),
    ]

    var body: some View {
        List {
            Section {
                Text("licenses.headerNote")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Section {
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: AliPlayDesign.Spacing.xSmall) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(item.name)
                                .font(.headline)
                            Spacer()
                            Text(item.license)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.trailing)
                        }
                        Text(item.summaryKey)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, AliPlayDesign.Spacing.xSmall)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(Text("settings.licenses"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
