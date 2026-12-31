import SwiftUI

/// „Merlin-Apps und Erweiterungen“ aus dem Zahnrad-Menü der Artikelliste. Jede
/// Zeile öffnet ihren Link im Standardbrowser. Die Zeilen heißen nach der
/// Plattform, Eigennamen werden nicht übersetzt.
struct MerlinAppsView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if let web = MerlinPlatformLinks.web {
                    linkRow("Web", "globe", web)
                }
                linkRow("Firefox", "globe", MerlinPlatformLinks.firefox)
                linkRow("Edge", "globe", MerlinPlatformLinks.edge)
                linkRow("Thunderbird", "envelope", MerlinPlatformLinks.thunderbird)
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

    private func linkRow(_ title: String, _ icon: String, _ url: URL) -> some View {
        Link(destination: url) {
            Label(title, systemImage: icon)
        }
    }
}
