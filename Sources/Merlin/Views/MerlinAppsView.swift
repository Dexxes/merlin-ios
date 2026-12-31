import SwiftUI

/// „Merlin-Apps und Erweiterungen“ aus dem Zahnrad-Menü der Artikelliste. Die
/// Web-Oberfläche öffnet sich, Erweiterungen installiert man am Rechner, deshalb
/// wird ihr Store-Link geteilt. Die Zeilen heißen nach der Plattform,
/// Eigennamen werden nicht übersetzt.
struct MerlinAppsView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let web = MerlinPlatformLinks.web {
                        Link(destination: web) {
                            Label("Web", systemImage: "globe")
                        }
                    }
                    shareRow("Firefox", "puzzlepiece.extension", MerlinPlatformLinks.firefox)
                    shareRow("Edge", "puzzlepiece.extension", MerlinPlatformLinks.edge)
                    shareRow("Thunderbird", "envelope", MerlinPlatformLinks.thunderbird)
                } footer: {
                    Text(L("settings.apps.footer"))
                }
            }
            .navigationTitle(L("settings.apps.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("common.done")) { dismiss() }
                }
            }
        }
    }

    private func shareRow(_ title: String, _ icon: String, _ url: URL) -> some View {
        ShareLink(item: url) {
            Label(title, systemImage: icon)
        }
    }
}
