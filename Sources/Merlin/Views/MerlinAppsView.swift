import SwiftUI

/// Einstellungen → „Merlin-Apps und Erweiterungen“: dieselben Links wie im
/// Tour-Schritt „Zusammenspiel“. Die Web-Oberfläche öffnet sich, Erweiterungen
/// installiert man am Rechner, deshalb wird ihr Store-Link geteilt.
struct MerlinAppsView: View {
    var body: some View {
        Form {
            Section {
                if let web = MerlinPlatformLinks.web {
                    Link(destination: web) {
                        Label(L("onboarding.crossPromo.web"), systemImage: "globe")
                    }
                }
                shareRow(L("onboarding.crossPromo.firefox"), "puzzlepiece.extension",
                         MerlinPlatformLinks.firefox)
                shareRow(L("onboarding.crossPromo.edge"), "puzzlepiece.extension",
                         MerlinPlatformLinks.edge)
                shareRow(L("onboarding.crossPromo.thunderbird"), "envelope",
                         MerlinPlatformLinks.thunderbird)
            } footer: {
                Text(L("settings.apps.footer"))
            }
        }
        .navigationTitle(L("settings.apps.title"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func shareRow(_ title: String, _ icon: String, _ url: URL) -> some View {
        ShareLink(item: url) {
            Label(title, systemImage: icon)
        }
    }
}
