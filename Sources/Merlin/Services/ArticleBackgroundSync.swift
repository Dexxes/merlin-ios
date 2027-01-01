import Foundation

/// Holt im Hintergrund die ungelesenen Artikel samt Bildern, damit anderswo
/// Gespeichertes schon offline bereitliegt, ohne dass die App geöffnet wurde.
/// Läuft im App-Refresh der Erinnerungen mit (siehe `MerlinApp`), höchstens
/// alle drei Stunden; wann iOS ihn ausführt, entscheidet das System.
///
/// Bilder folgen der Einstellung „nur im WLAN“ (`ImageCacheService`). Wer
/// Artikel gar nicht offline speichert (0 Tage), bekommt auch keinen Abruf.
enum ArticleBackgroundSync {

    private static let lastRunKey = "merlin_article_background_sync"
    private static let interval: TimeInterval = 3 * 60 * 60
    private static let pageSize = 50
    private static let maxPages = 4

    static func runIfDue() async {
        guard CredentialsStore.shared.isConfigured,
              PreferencesStore.shared.cacheRetentionDays > 0 else { return }
        let lastRun = UserDefaults.standard.double(forKey: lastRunKey)
        guard Date().timeIntervalSince1970 - lastRun >= interval else { return }

        // Erst eigene Änderungen hochladen, sonst überschreibt der Server-Stand
        // sie im Cache.
        await OfflineMutationQueue.shared.drain()
        guard OfflineMutationQueue.shared.isEmpty else { return }

        var articles: [Article] = []
        var complete = false
        do {
            for page in 0..<maxPages {
                let fetched = try await MerlinAPI.shared.getArticles(
                    isArchived: false, limit: pageSize, offset: page * pageSize)
                articles += fetched
                if fetched.count < pageSize {
                    complete = true
                    break
                }
            }
        } catch {
            return   // der nächste Lauf holt es nach
        }

        // Währenddessen abgemeldet: nichts vom alten Konto in den geleerten
        // Cache schreiben.
        guard CredentialsStore.shared.isConfigured else { return }
        await ArticleCacheService.shared.upsert(articles)
        if complete {
            let ids = Set(articles.map(\.id))
            for filter in ArticleFilter.allCases where filter.kind == .unread {
                await ArticleCacheService.shared.removeMissing(filter: filter, serverIds: ids)
            }
        }
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastRunKey)
        await ImageCacheService.shared.prefetch(for: articles)
    }
}
