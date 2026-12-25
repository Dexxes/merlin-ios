import AVFoundation
import Foundation

/// Wiedergabeposition von Audio und Video: lokal in `PreferencesStore`, zum Server über
/// `ProgressSyncQueue.media`. Wie bei der Leseposition gewinnt der neuere Zeitstempel, und
/// die Einstellung „Lesefortschritt speichern“ schaltet den Server-Push ab.
enum MediaPositionStore {

    /// Gemerkte Position in Sekunden (0 = von vorn), nur lokaler Stand.
    static func position(for articleId: Int) -> Double {
        PreferencesStore.shared.savedMediaPosition(for: articleId)
    }

    /// Wie oben, übernimmt vorher den Stand aus `article`, falls er neuer ist.
    static func position(for article: Article) -> Double {
        merge(article)
        return position(for: article.id)
    }

    /// Übernimmt den Server-Stand eines Artikels, falls er neuer als der lokale ist.
    @discardableResult
    static func merge(_ article: Article) -> Bool {
        mergeInline(article)
        guard let position = article.mediaPosition, let updatedAt = article.mediaUpdatedAt,
              updatedAt > PreferencesStore.shared.savedMediaTimestamp(for: article.id) else { return false }
        PreferencesStore.shared.saveMediaPosition(position, updatedAt: updatedAt, for: article.id)
        return true
    }

    // MARK: – Player mitten im Artikeltext

    /// Artikel, deren Server Stände je Player speichert.
    nonisolated(unsafe) private static var inlineSyncArticles: Set<Int> = []
    nonisolated(unsafe) private static var inlinePushedAt: [String: Int] = [:]
    private static let lock = NSLock()

    private static func mergeInline(_ article: Article) {
        guard let server = article.inlineMediaPositions else { return }
        lock.lock(); inlineSyncArticles.insert(article.id); lock.unlock()
        let local = PreferencesStore.shared.savedInlineMediaPositions(for: article.id)
        for (media, state) in server where state.updatedAt > (local[media]?.updatedAt ?? 0) {
            PreferencesStore.shared.saveInlineMediaPosition(state, media: media, for: article.id)
        }
    }

    static func position(for articleId: Int, media: String) -> Double {
        PreferencesStore.shared.savedInlineMediaPositions(for: articleId)[media]?.position ?? 0
    }

    /// Wie `save`, für einen Player im Text. Zum Server höchstens alle 15 s bzw. bei `flush`;
    /// ein gescheiterter Push wird mit dem nächsten Speichern nachgeholt.
    static func save(_ seconds: Double, duration: Double, for articleId: Int, media: String, flush: Bool) {
        guard seconds.isFinite else { return }
        let nearEnd = duration.isFinite && duration > 0 && seconds > duration - 5
        let position = seconds <= 1 || nearEnd ? 0 : seconds
        let now = Int(Date().timeIntervalSince1970 * 1000)
        PreferencesStore.shared.saveInlineMediaPosition(
            InlineMediaPosition(position: position, updatedAt: now), media: media, for: articleId)

        let key = "\(articleId)|\(media)"
        lock.lock()
        let push = PreferencesStore.shared.saveProgress && inlineSyncArticles.contains(articleId)
            && (flush || now - (inlinePushedAt[key] ?? 0) >= 15_000)
        if push { inlinePushedAt[key] = now }
        lock.unlock()
        guard push else { return }
        Task {
            try? await MerlinAPI.shared.updateMediaPosition(articleId, position: position, updatedAt: now, media: media)
        }
    }

    /// Fragt den Server: die Position, falls dort eine neuere liegt, sonst nil (auch offline).
    static func newerServerPosition(for articleId: Int) async -> Double? {
        guard let article = try? await MerlinAPI.shared.getArticle(articleId), merge(article) else { return nil }
        return position(for: articleId)
    }

    /// Merkt sich den Stand; ganz am Anfang und kurz vor dem Ende zählt als „von vorn“.
    static func save(_ seconds: Double, duration: Double, for articleId: Int, flush: Bool) {
        guard seconds.isFinite else { return }
        let nearEnd = duration.isFinite && duration > 0 && seconds > duration - 5
        let position = seconds <= 1 || nearEnd ? 0 : seconds
        let now = Int(Date().timeIntervalSince1970 * 1000)
        PreferencesStore.shared.saveMediaPosition(position, updatedAt: now, for: articleId)
        guard PreferencesStore.shared.saveProgress else { return }
        ProgressSyncQueue.media.enqueue(articleId: articleId, progress: position, updatedAt: now)
        if flush {
            ProgressSyncQueue.media.flush()
        } else {
            ProgressSyncQueue.media.pushSoon()
        }
    }
}

/// Hält die Position eines `AVPlayer` fest (nativer Videoplayer). Der periodische Beobachter
/// feuert auch beim Spulen, Starten und Anhalten.
@MainActor
final class MediaPositionTracker {
    private let player: AVPlayer
    private let articleId: Int
    private var observer: Any?
    /// Erst nach `resume()` wird gemerkt, damit ein bloß geladener Player nichts überschreibt.
    private var started = false
    private var lastSaved: Double = 0

    init(player: AVPlayer, articleId: Int) {
        self.player = player
        self.articleId = articleId
        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        observer = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { @Sendable [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    /// Vor dem ersten `play()`: an die gemerkte Stelle springen.
    func resume() {
        let position = MediaPositionStore.position(for: articleId)
        lastSaved = position
        if position > 1 {
            player.seek(to: CMTime(seconds: position, preferredTimescale: 600),
                        toleranceBefore: .zero, toleranceAfter: .zero)
        }
        started = true
    }

    /// Stand sofort sichern und zum Server geben, danach nichts mehr beobachten.
    func stop() {
        save(flush: true)
        if let observer { player.removeTimeObserver(observer) }
        observer = nil
    }

    /// Stand sofort sichern (Player bleibt in Gebrauch).
    func flush() {
        save(flush: true)
    }

    private func tick() {
        let paused = player.rate == 0
        guard paused || abs(player.currentTime().seconds - lastSaved) >= 5 else { return }
        save(flush: paused)
    }

    private func save(flush: Bool) {
        let seconds = player.currentTime().seconds
        // Unveränderten Stand nicht neu stempeln; solange noch geladen wird, meldet der Player 0.
        guard started, player.currentItem?.status == .readyToPlay,
              seconds.isFinite, abs(seconds - lastSaved) >= 1 else { return }
        lastSaved = seconds
        let duration = player.currentItem?.duration.seconds ?? 0
        MediaPositionStore.save(seconds, duration: duration, for: articleId, flush: flush)
    }
}
