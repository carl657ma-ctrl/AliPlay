import SwiftUI

struct DefaultPlayerGuideView: View {
    var body: some View {
        List {
            Section {
                Text("defaultGuide.notice")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Section {
                stepRow(number: 1, textKey: "defaultGuide.step1")
                stepRow(number: 2, textKey: "defaultGuide.step2")
                stepRow(number: 3, textKey: "defaultGuide.step3")
                stepRow(number: 4, textKey: "defaultGuide.step4")
                stepRow(number: 5, textKey: "defaultGuide.step5")
            } header: {
                Text("defaultGuide.section.steps")
            }

            Section {
                Label {
                    Text("defaultGuide.repeatFormats")
                        .font(.subheadline)
                } icon: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .foregroundStyle(Color.accentColor)
                }

                Label {
                    Text("defaultGuide.quickLookTip")
                        .font(.subheadline)
                } icon: {
                    Image(systemName: "eye.slash")
                        .foregroundStyle(Color.accentColor)
                }
            } header: {
                Text("defaultGuide.section.tips")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(Text("settings.setAsDefault"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func stepRow(number: Int, textKey: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: AliPlayDesign.Spacing.medium) {
            Text("\(number)")
                .font(.footnote.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .frame(minWidth: 26, minHeight: 26)
                .background(Capsule().fill(Color.accentColor))
                .accessibilityHidden(true)

            Text(textKey)
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, AliPlayDesign.Spacing.xSmall)
    }
}
