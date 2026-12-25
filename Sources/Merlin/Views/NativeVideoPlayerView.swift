import SwiftUI
import AVKit
import UIKit

// MARK: – Host detection (mirrors VideoPlayer.vue's NATIVE_VIDEO_HOSTS/hasNativeVideoHost())

/// ARD-, ZDF-, 3sat- und Arte-Mediathek-Artikel können vom Server (siehe
/// `VideoStreamResolverService` in merlin-nextcloud/merlin-server) in eine direkt abspielbare
/// HLS-Stream-URL aufgelöst werden. Dieser Host-Check entscheidet, ob es sich überhaupt lohnt,
/// den `/video-stream`-Endpunkt für einen Artikel anzufragen.
enum NativeVideoHost {
    private static let hosts = ["ardmediathek.de", "zdf.de", "3sat.de", "arte.tv"]

    static func matches(_ urlString: String) -> Bool {
        guard let host = URL(string: urlString)?.host?.lowercased() else { return false }
        return hosts.contains { host == $0 || host.hasSuffix(".\($0)") }
    }
}

// MARK: – Native player card (embedded inline in ArticleReaderView, above the article content)

/// Lädt und spielt den nativen ARD/ZDF/Arte-Stream für einen Artikel ab. Fragt den
/// `/video-stream`-Endpunkt nur einmal pro Artikel ab (`.task(id: articleId)`) und blendet sich
/// den Player aus, wenn kein Stream verfügbar ist (z. B. Sendung nicht mehr online oder wegen
/// Jugendschutz erst abends abrufbar). Das Titelbild bleibt dann trotzdem stehen: der Reader
/// blendet es bei Mediathek-Artikeln im Text aus, weil es sonst als Player-Cover doppelt
/// erschiene - ohne Player fehlte es sonst ganz.
struct NativeVideoPlayerCard: View {
    let articleId: Int
    /// Artikel-Titelbild - dient als Player-Cover (wie das `poster`-Attribut bei HTML5-Video),
    /// bis der Nutzer auf Play tippt, statt sofort einen schwarzen Player-Rahmen zu zeigen.
    let posterURL: URL?
    /// Tonstufen Akzent → Hintergrund unter dem Video, wie unter einem Titelbild.
    let steps: [(height: CGFloat, color: Color)]

    /// Diagnose-Ausgabe für den `/video-stream`-Ladezustand - nur bei Developer Mode sichtbar
    /// (siehe Settings → Entwickler). War zeitweise unconditional, um zu beweisen, dass diese
    /// View überhaupt gemountet wird; jetzt bestätigt, also wieder hinter dem Toggle.
    @AppStorage("merlin_developer_mode") private var developerMode: Bool = false

    private enum LoadPhase {
        case idle, loading, failed(String), ok(Int)
    }

    @State private var variants: [MerlinAPI.VideoStreamVariant] = []
    @State private var selectedIndex = 0
    @State private var player: AVPlayer?
    @State private var tracker: MediaPositionTracker?
    @State private var phase: LoadPhase = .idle
    @State private var showCover = true
    @State private var isFullScreen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if developerMode {
                Text("NativeVideoPlayerCard aktiv (Artikel \(articleId))")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(.red)
                phaseText
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.orange)
            }

            if !variants.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    if let player {
                        ZStack(alignment: .topTrailing) {
                            VideoPlayer(player: player)
                                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                                .frame(maxWidth: .infinity)

                            if showCover, let posterURL {
                                CachedAsyncImage(url: posterURL) { image in
                                    image.aspectRatio(16.0 / 9.0, contentMode: .fill)
                                } placeholder: {
                                    Color.black
                                }
                                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                                .frame(maxWidth: .infinity)
                                .clipped()
                                .overlay {
                                    Image(systemName: "play.circle.fill")
                                        .font(.system(size: 54))
                                        .foregroundStyle(.white)
                                        .shadow(radius: 6)
                                }
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    showCover = false
                                    activateAudioSession()
                                    tracker?.resume()
                                    player.play()
                                }
                            } else {
                                // Vollbild-Umschalter erst sichtbar, sobald die Wiedergabe
                                // begonnen hat - auf dem Cover würde er nur den Play-Tap stören.
                                Button {
                                    isFullScreen = true
                                } label: {
                                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .padding(8)
                                        .background(.black.opacity(0.45), in: Circle())
                                }
                                .padding(8)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }

                    stepBands

                    if variants.count > 1 {
                        Picker(L("articleReader.video.variant"), selection: $selectedIndex) {
                            ForEach(Array(variants.enumerated()), id: \.offset) { idx, variant in
                                Text(variant.label).tag(idx)
                            }
                        }
                        .pickerStyle(.menu)
                        .padding(.horizontal, 20)
                        .padding(.top, 6)
                    }
                }
                .onChange(of: selectedIndex) { _, newIndex in
                    loadPlayer(for: variants[newIndex])
                }
            } else if let posterURL {
                // Noch kein oder gar kein Stream: Titelbild ohne Play-Symbol zeigen.
                CachedAsyncImage(url: posterURL) { image in
                    image.aspectRatio(16.0 / 9.0, contentMode: .fill)
                } placeholder: {
                    Color.secondary.opacity(0.15)
                }
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .clipped()
                stepBands
            } else {
                stepBands
            }
        }
        .task(id: articleId) {
            await load()
        }
        // Reader geschlossen (auch beim Wechsel ins Vollbild, deshalb läuft die Beobachtung weiter).
        .onDisappear { tracker?.flush() }
        .fullScreenCover(isPresented: $isFullScreen) {
            if let player {
                NativeVideoFullScreenView(player: player, isPresented: $isFullScreen)
                    .ignoresSafeArea()
            }
        }
    }

    private var stepBands: some View {
        VStack(spacing: 0) {
            ForEach(steps.indices, id: \.self) { i in
                Rectangle()
                    .fill(steps[i].color)
                    .frame(height: steps[i].height)
            }
        }
    }

    /// Ohne `.playback` bleibt das Video stumm, sobald der Klingelton ausgeschaltet ist.
    private func activateAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback)
        try? session.setActive(true)
    }

    @ViewBuilder
    private var phaseText: some View {
        switch phase {
        case .idle:                Text("Phase: idle (task noch nicht gestartet)")
        case .loading:              Text("Phase: lädt /video-stream …")
        case .failed(let message): Text("Phase: fehlgeschlagen – \(message)")
        case .ok(let count):       Text("Phase: ok – \(count) Variante(n)")
        }
    }

    private func load() async {
        phase = .loading
        variants = []
        tracker?.stop()
        tracker = nil
        player = nil

        do {
            let response = try await MerlinAPI.shared.getVideoStream(articleId: articleId)
            guard response.available,
                  let responseVariants = response.variants, !responseVariants.isEmpty
            else {
                phase = .failed("available=\(response.available), variants=\(response.variants?.count ?? 0)")
                return
            }

            variants = responseVariants
            selectedIndex = min(max(response.defaultIndex ?? 0, 0), responseVariants.count - 1)
            phase = .ok(responseVariants.count)
            loadPlayer(for: responseVariants[selectedIndex])
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    private func loadPlayer(for variant: MerlinAPI.VideoStreamVariant) {
        guard let url = URL(string: variant.url) else { return }
        let item = AVPlayerItem(url: url)
        tracker?.stop()
        let newPlayer = AVPlayer(playerItem: item)
        player = newPlayer
        tracker = MediaPositionTracker(player: newPlayer, articleId: articleId)
        showCover = true

        // Arte liefert mehrsprachige Untertitelspuren im selben Manifest — ohne explizite
        // Auswahl spielt AVPlayer die erste Spur, die selten zur Sprachfassung passt (siehe
        // hls.js-Handling in VideoPlayer.vue, das dieselbe Spur erzwingt).
        guard let subtitleLanguage = variant.subtitleLanguage else { return }
        Task {
            guard let group = try? await item.asset.loadMediaSelectionGroup(for: .legible) else { return }
            let locale = Locale(identifier: subtitleLanguage)
            let matches = AVMediaSelectionGroup.mediaSelectionOptions(from: group.options, with: locale)
            if let option = matches.first {
                item.select(option, in: group)
            }
        }
    }
}

// MARK: – Fullscreen presentation

/// Vollbild-Ansicht für den nativen ARD/ZDF/Arte-Player - denselben `AVPlayer` weiterreichen
/// statt einen zweiten zu erzeugen, damit Wiedergabeposition und -status beim Auf-/Zuklappen
/// erhalten bleiben.
///
/// Der Schließen-Button ist bewusst kein eigenes SwiftUI-Overlay mehr: AVKit bietet keine
/// öffentliche API, um den Sichtbarkeits-Status seiner eigenen (automatisch ein-/ausblendenden)
/// Bedienelemente abzufragen, ein separater Button liefe also zwangsläufig aus dem Takt.
/// Steckt man den `AVPlayerViewController` dagegen in einen `UINavigationController`, blendet
/// AVKit dessen Navigationsleiste selbst zusammen mit den Bedienelementen ein und aus - der
/// "Fertig"-Button in dieser Leiste ist dadurch garantiert synchron, ganz ohne eigenen Timer
/// oder Toggle-State.
private struct NativeVideoFullScreenView: UIViewControllerRepresentable {
    let player: AVPlayer
    @Binding var isPresented: Bool

    func makeUIViewController(context: Context) -> UINavigationController {
        let playerViewController = AVPlayerViewController()
        playerViewController.player = player
        playerViewController.view.backgroundColor = .black
        playerViewController.navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: L("common.done"),
            style: .done,
            target: context.coordinator,
            action: #selector(Coordinator.done)
        )

        let navigationController = UINavigationController(rootViewController: playerViewController)
        navigationController.view.backgroundColor = .black
        navigationController.hidesBarsOnTap = true

        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        navigationController.navigationBar.standardAppearance = appearance
        navigationController.navigationBar.scrollEdgeAppearance = appearance
        navigationController.navigationBar.tintColor = .white
        return navigationController
    }

    func updateUIViewController(_ uiViewController: UINavigationController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(isPresented: $isPresented)
    }

    final class Coordinator {
        private let isPresented: Binding<Bool>

        init(isPresented: Binding<Bool>) {
            self.isPresented = isPresented
        }

        @objc func done() {
            isPresented.wrappedValue = false
        }
    }
}
