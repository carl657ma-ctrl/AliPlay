import SwiftUI

struct AboutView: View {
    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
    }

    private var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }

    var body: some View {
        List {
            Section {
                VStack(spacing: AliPlayDesign.Spacing.medium) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [Color(red: 0.08, green: 0.20, blue: 0.40), Color(red: 0.04, green: 0.08, blue: 0.18)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: 76, height: 76)

                        Image(systemName: "play.fill")
                            .font(.system(size: 32, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .accessibilityHidden(true)

                    VStack(spacing: AliPlayDesign.Spacing.xSmall) {
                        Text("app.name")
                            .font(.title2.weight(.bold))

                        Text(verbatim: "\(appVersion) (\(buildNumber))")
                            .font(.subheadline)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }

                    Text("about.tagline")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, AliPlayDesign.Spacing.medium)
            }

            Section {
                Label {
                    Text("about.privacyBody")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "hand.raised.fill")
                        .foregroundStyle(Color.accentColor)
                }
            } header: {
                Text("about.section.privacy")
            }

            Section {
                NavigationLink {
                    DefaultPlayerGuideView()
                } label: {
                    Label("settings.setAsDefault", systemImage: "folder.badge.gearshape")
                }

                NavigationLink {
                    LicensesView()
                } label: {
                    Label("settings.licenses", systemImage: "doc.text")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(Text("settings.about"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
