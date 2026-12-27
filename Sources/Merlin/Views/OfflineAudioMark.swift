import SwiftUI

/// Zeichen in Karte und Liste: Das Vorlese-Audio liegt auf dem Gerät.
/// Kopfhörer mit nach außen versetzter Pfeil-Plakette, einfarbig.
struct OfflineAudioMark: View {
    let articleId: Int
    @ObservedObject private var store = OfflineAudioStore.shared

    var body: some View {
        if store.stored.contains(articleId) {
            Image(systemName: "headphones")
                .font(.system(size: 11, weight: .medium))
                .padding(.trailing, 6)
                .padding(.bottom, 5)
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 8.5, weight: .bold))
                }
                .foregroundStyle(.secondary)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L("tts.offline.downloaded"))
        }
    }
}
