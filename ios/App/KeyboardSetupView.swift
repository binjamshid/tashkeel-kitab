import SwiftUI
import UIKit

struct KeyboardSetupView: View {
    @Environment(\.openURL) private var openURL
    @State private var settingsUnavailable = false

    var body: some View {
        List {
            Section("setup.enable.heading") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("setup.enable.path")
                    Text("setup.enable.switch")
                }

                Button(action: openSettings) {
                    Label("setup.enable.openSettings", systemImage: "gearshape")
                        .frame(minHeight: 44, alignment: .leading)
                }
                .accessibilityIdentifier("tashkeel.openSettings")

                if settingsUnavailable {
                    Text("setup.enable.settingsUnavailable")
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Link(destination: TashkeelWebPage.privacyPolicy.url) {
                    Label("links.privacyPolicy", systemImage: "lock")
                        .frame(minHeight: 44, alignment: .leading)
                }
                .accessibilityHint(Text("links.opensInBrowser"))
                .accessibilityIdentifier("tashkeel.setup.privacyPolicy")

                Link(destination: TashkeelWebPage.help.url) {
                    Label("links.help", systemImage: "questionmark.circle")
                        .frame(minHeight: 44, alignment: .leading)
                }
                .accessibilityHint(Text("links.opensInBrowser"))
                .accessibilityIdentifier("tashkeel.setup.help")
            }

            Section("setup.typing.heading") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("setup.typing.direct.title")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Text("setup.typing.direct.body")
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("setup.typing.preview.title")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Text("setup.typing.preview.body")
                    Text("setup.typing.confirm")
                    Text("setup.typing.send")
                }
            }

            Section("setup.privacy.heading") {
                Text("setup.privacy.fullAccess")
                Text("setup.privacy.text")
            }

            Section("analysis.help") {
                Text("analysis.help.body")
                Text("analysis.help.source")
                Link("Tanzil.net", destination: URL(string: "https://tanzil.net/")!)
                    .accessibilityHint(Text("links.opensInBrowser"))
            }

            Section("setup.credits.heading") {
                Text("setup.credits.font")
                Text("setup.credits.outlines")
                NavigationLink("analysis.modelNotice") {
                    LicenseNoticeView(title: "analysis.modelNotice", resource: "ArabicScorer-LICENSE")
                }
                if ArabicProviders.sentencePin != nil || ArabicProviders.keyboardPin != nil {
                    Text("analysis.researchNotice")
                    Text(verbatim: "github.com/qcri/advancing-arabic-diacritization")
                        .font(.caption).textSelection(.enabled).environment(\.layoutDirection, .leftToRight)
                }
                if ArabicProviders.syntaxPin != nil {
                    Text("analysis.syntaxNotice")
                    Text(verbatim: "github.com/UniversalDependencies/UD_Arabic-PADT/tree/r2.17")
                        .font(.caption).textSelection(.enabled).environment(\.layoutDirection, .leftToRight)
                    NavigationLink("analysis.syntaxLicense") {
                        LicenseNoticeView(title: "analysis.syntaxLicense", resource: "ArabicSyntax-LICENSE")
                    }
                }
                NavigationLink("verse.credits") {
                    LicenseNoticeView(title: "verse.credits", resource: "MASAQ-LICENSE")
                }
                NavigationLink("setup.license.code") {
                    LicenseNoticeView(title: "setup.license.code", resource: "LICENSE")
                }
                NavigationLink("setup.license.font") {
                    LicenseNoticeView(title: "setup.license.font", resource: "OFL")
                }
            }
        }
        .navigationTitle("setup.title")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else {
            settingsUnavailable = true
            return
        }
        openURL(url) { accepted in
            settingsUnavailable = !accepted
        }
    }
}

enum TashkeelWebPage: String {
    case privacyPolicy = "privacy"
    case help = "support"

    var url: URL {
        let anchor = Bundle.main.preferredLocalizations.first == "en" ? "#en" : ""
        return URL(string: "https://binjamshid.com/tashkeel/\(rawValue).html\(anchor)")!
    }
}

private struct LicenseNoticeView: View {
    let title: LocalizedStringKey
    let resource: String

    var body: some View {
        ScrollView {
            Group {
                if let url = Bundle.main.url(forResource: resource, withExtension: "txt"),
                   let notice = try? String(contentsOf: url, encoding: .utf8) {
                    Text(verbatim: notice)
                        .font(.footnote)
                        .environment(\.layoutDirection, .leftToRight)
                } else {
                    Text("setup.license.unavailable")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
