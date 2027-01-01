import SwiftUI

/// Zeigt beim ersten Öffnen eines Text-Artikels einmalig, was im Reader geht.
/// Während die App-Tour läuft (`merlin_tour_done` ist dann false), nicht.
struct ReaderHintsModifier: ViewModifier {
    /// Text-Artikel mit Inhalt, und im Reader ist nichts anderes offen.
    let eligible: Bool
    let showQuote: Bool

    @State private var isPresented = false
    @AppStorage("merlin_tour_done") private var tourDone: Bool = false

    init(eligible: Bool, showQuote: Bool) {
        self.eligible = eligible
        self.showQuote = showQuote
    }

    func body(content: Content) -> some View {
        content
            .task(id: eligible && tourDone) {
                guard eligible, tourDone, !FirstRunStore.shared.readerHintsSeen else { return }
                // Erst, wenn der Reader steht.
                try? await Task.sleep(for: .milliseconds(700))
                guard !Task.isCancelled else { return }
                isPresented = true
            }
            .sheet(isPresented: $isPresented) {
                ReaderHintsSheet(showQuote: showQuote)
                    .onAppear { FirstRunStore.shared.readerHintsSeen = true }
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
    }
}

private struct ReaderHintsSheet: View {
    let showQuote: Bool
    @Environment(\.dismiss) private var dismiss

    /// Öffentliche Links mit Kommentaren gibt es nur mit Nextcloud.
    private var hasComments: Bool { CredentialsStore.shared.supportsNextcloudOnlyFeatures }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(L("firstRun.readerHints.title"))
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    row("highlighter",
                        L("firstRun.readerHints.highlightTitle"),
                        L("firstRun.readerHints.highlightBody"))
                    row("speaker.wave.2",
                        L("firstRun.readerHints.ttsTitle"),
                        L("firstRun.readerHints.ttsBody"))
                    if showQuote {
                        row("text.quote",
                            L("firstRun.readerHints.quoteTitle"),
                            L("firstRun.readerHints.quoteBody"))
                    }
                    shareRow
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button {
                dismiss()
            } label: {
                Text(L("firstRun.readerHints.gotIt"))
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
        }
    }

    private var shareRow: some View {
        row("square.and.arrow.up",
            hasComments ? L("firstRun.readerHints.shareTitle") : L("firstRun.readerHints.shareTitleNoComments"),
            hasComments ? L("firstRun.readerHints.shareBody") : L("firstRun.readerHints.shareBodyNoComments"))
    }

    private func row(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
