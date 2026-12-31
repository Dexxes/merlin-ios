import SwiftUI

/// „Merlin-Apps und Erweiterungen“ aus dem Zahnrad-Menü der Artikelliste. Jede
/// Zeile öffnet ihren Link im Standardbrowser, das Symbol rechts teilt ihn. Die Zeilen heißen nach der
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
        // .borderless, sonst löste ein Tipp auf die Zeile beide Aktionen aus.
        HStack {
            Link(destination: url) {
                Label(title, systemImage: icon)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            ShareLink(item: url) {
                Image(systemName: "square.and.arrow.up")
            }
            .accessibilityLabel("\(L("onboarding.crossPromo.shareLink")): \(title)")
        }
        .buttonStyle(.borderless)
    }
}
