import Foundation

/// Persists Article objects (including full content) to disk so the app
/// remains usable when the device is offline.
///
/// **Eviction policy:** Articles are kept for `PreferencesStore.shared.cacheRetentionDays`
/// days since they were last synced (upserted) locally — applies uniformly to
/// ALL articles regardless of archive/favorite status. User-configurable via
/// Settings → Cache ("Artikel offline speichern", 0–365 Tage). 0 days means
/// nothing is retained beyond the current session. Deleted articles are
/// removed immediately. The cache is an additive merge keyed by article ID —
/// fetching the Unread list does not discard previously cached Favorites, etc.
actor ArticleCacheService {

    static let shared = ArticleCacheService()
    private init() {}

    /// Wraps a cached article with the local timestamp of its last sync –
    /// drives retention-based eviction. `cachedAt` is purely local bookkeeping,
    /// never sent to/received from the server.
    private struct CacheEntry: Codable {
        var article: Article
        var cachedAt: Date
    }

    // MARK: – In-memory store (loaded lazily from disk)

    private var cache: [Int: CacheEntry] = [:]
    private var isLoaded = false

    // MARK: – Disk location

    private var cacheURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory,
                                           in: .userDomainMask)[0]
            .appendingPathComponent("merlin", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir,
                                                 withIntermediateDirectories: true)
        return dir.appendingPathComponent("article-cache.json")
    }

    // MARK: – Public API

    /// Returns cached articles that match `filter` / `tagIds` (a tag plus its
    /// sub-tags), evicting stale entries first.  Returns an empty array when
    /// no cache exists yet.
    func loadFiltered(filter: ArticleFilter, tagIds: Set<Int>?, showArchivedForTag: Bool = false) -> [Article] {
        loadFromDiskIfNeeded()
        evictExpiredInternal()
        let matching = cache.values
            .map(\.article)
            .filter { matches(article: $0, filter: filter, tagIds: tagIds, showArchivedForTag: showArchivedForTag) }
        if filter == .pagesFavorites || filter == .videosFavorites {
            return matching.sorted { ($0.favoritedAt ?? "") > ($1.favoritedAt ?? "") }
        }
        if filter == .pagesContinue || filter == .videosContinue {
            return matching.sorted { ($0.scrollUpdatedAt ?? 0) > ($1.scrollUpdatedAt ?? 0) }
        }
        return matching.sorted { $0.createdAt > $1.createdAt }
    }

    /// All cached articles without any filter (independent of archive/favorite
    /// status or Pages/Videos/Audio category) - for fallback lookups that go beyond
    /// the `ArticleFilter` views, e.g. warming the image cache at launch.
    func loadAllCached() -> [Article] {
        loadFromDiskIfNeeded()
        return cache.values.map(\.article)
    }

    /// Merges a batch of articles into the cache and writes to disk. Refreshes
    /// `cachedAt` for every entry — retention counts from the most recent sync,
    /// not the first time the article was ever cached.
    func upsert(_ articles: [Article]) {
        // Archivierte Artikel behalten kein Offline-Audio.
        let archived = articles.filter(\.isArchived).map(\.id)
        if !archived.isEmpty {
            Task { @MainActor in archived.forEach { OfflineAudioStore.shared.remove($0) } }
        }
        loadFromDiskIfNeeded()
        let now = Date()
        for a in articles { cache[a.id] = CacheEntry(article: a, cachedAt: now) }
        saveToDisk()
    }

    /// Merges a single article into the cache and writes to disk.
    func upsert(_ article: Article) {
        upsert([article])
    }

    /// Looks up a single cached article by id, independent of any filter
    /// (i.e. works for archived articles too). Used as an offline fallback
    /// when resolving a deep link (e.g. a tapped reminder notification) for
    /// an article that isn't in the caller's currently loaded, filtered list.
    func article(id: Int) -> Article? {
        loadFromDiskIfNeeded()
        return cache[id]?.article
    }

    /// Removes a single article (called after a permanent delete).
    func remove(id: Int) {
        Task { @MainActor in OfflineAudioStore.shared.remove(id) }
        loadFromDiskIfNeeded()
        cache.removeValue(forKey: id)
        saveToDisk()
    }

    /// Drops entries that `filter` would list but the server no longer returns
    /// (archived or deleted elsewhere). Only call with the COMPLETE server list
    /// for that filter, otherwise older articles would be lost.
    func removeMissing(filter: ArticleFilter, serverIds: Set<Int>) {
        loadFromDiskIfNeeded()
        let stale = cache.values
            .map(\.article)
            .filter { filter.matches($0) && !serverIds.contains($0.id) }
        guard !stale.isEmpty else { return }
        for article in stale { cache.removeValue(forKey: article.id) }
        saveToDisk()
    }

    /// Explicitly evicts articles past the configured retention window.
    /// Called once at app launch so stale data never accumulates silently.
    func evict() {
        loadFromDiskIfNeeded()
        evictExpiredInternal()
    }

    /// Wipes the entire cache (e.g. on logout / account change).
    func clear() {
        Task { @MainActor in OfflineAudioStore.shared.clear() }
        cache = [:]
        isLoaded = false
        try? FileManager.default.removeItem(at: cacheURL)
    }

    // MARK: – Eviction

    private func evictExpiredInternal() {
        let retentionDays = PreferencesStore.shared.cacheRetentionDays
        let cutoff = Date().addingTimeInterval(-Double(retentionDays) * 86_400)

        let before = cache.count
        cache = cache.filter { _, entry in entry.cachedAt > cutoff }
        if cache.count != before { saveToDisk() }
    }

    // MARK: – Filter replication (mirrors ArticlesViewModel.fetchForFilter)

    private func matches(article: Article, filter: ArticleFilter, tagIds: Set<Int>?, showArchivedForTag: Bool = false) -> Bool {
        // Einzel-Tag-Ansicht ignoriert den aktiven Filter komplett (siehe
        // `ArticlesViewModel.fetchForFilter`) – stattdessen entscheidet
        // `showArchivedForTag`, ob archivierte Artikel mitgezählt werden.
        filter.matches(article, tagIds: tagIds, showArchivedForTag: showArchivedForTag)
    }

    // MARK: – Persistence

    private func loadFromDiskIfNeeded() {
        guard !isLoaded else { return }
        isLoaded = true
        guard let data    = try? Data(contentsOf: cacheURL),
              let entries = try? JSONDecoder().decode([CacheEntry].self, from: data)
        else { return }
        for e in entries { cache[e.article.id] = e }
    }

    private func saveToDisk() {
        guard let data = try? JSONEncoder().encode(Array(cache.values)) else { return }
        try? data.write(to: cacheURL, options: .atomic)
    }
}
