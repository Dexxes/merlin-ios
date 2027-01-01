import Foundation
import Observation

// MARK: – Undo

/// Describes a single reversible mutation so shake-to-undo can replay it.
struct UndoableAction {
    enum Kind {
        case toggleFavorite
        case toggleArchive
    }
    let kind:        Kind
    let article:     Article   // snapshot BEFORE the mutation
    var description: String {
        switch kind {
        case .toggleFavorite:
            return article.isFavorite ? L("articleList.undo.unfavorite") : L("articleList.undo.favorite")
        case .toggleArchive:
            return article.isArchived ? L("articleList.undo.unarchive") : L("articleList.undo.archive")
        }
    }
}

// MARK: –

/// Oberste Inhaltskategorie eines Artikels (Seiten/Videos/Audio/Dateien),
/// analog zu den Gruppen in Sidebar.vue und ArticleController::index()
/// (contentType) in merlin-nextcloud. "Video" und "Audio" sind eigene
/// Kategorien, alles andere (inkl. "Mixed", also Text mit Medium) zählt zu den
/// Seiten. Dateien vom Handy („Merlin Dateien“, `fileId` gesetzt) stehen nur
/// unter Dateien, auch ein hochgeladenes Video.
enum ContentGroup {
    case pages, videos, audio, files

    init(category: String?) {
        switch category {
        case "Video": self = .videos
        case "Audio": self = .audio
        default:      self = .pages
        }
    }

    init(article: Article) {
        self = article.fileId != nil ? .files : ContentGroup(category: article.category)
    }

    /// Wert für den `contentType`-Parameter von `GET /api/articles`.
    var contentType: String {
        switch self {
        case .pages:  return "page"
        case .videos: return "video"
        case .audio:  return "audio"
        case .files:  return "file"
        }
    }
}

/// Drei oberste Kategorien (Seiten/Videos/Audio), je mit eigener
/// Weiter-/Unread(/Unseen/Unheard)-/Favorites-/Archive-Unteransicht - siehe
/// getCounts() in merlin-nextcloud/lib/Db/ArticleMapper.php für das
/// serverseitige Äquivalent dieser Aufteilung.
enum ArticleFilter: String, CaseIterable, Identifiable {
    case pagesContinue   = "PagesContinue"
    case pagesUnread     = "PagesUnread"
    case pagesFavorites  = "PagesFavorites"
    case pagesArchive    = "PagesArchive"
    case videosContinue  = "VideosContinue"
    case videosUnread    = "VideosUnread"
    case videosFavorites = "VideosFavorites"
    case videosArchive   = "VideosArchive"
    case audioContinue   = "AudioContinue"
    case audioUnread     = "AudioUnread"
    case audioFavorites  = "AudioFavorites"
    case audioArchive    = "AudioArchive"
    // Dateien: kein „Weiter…“ (Bilder und Dateien haben keinen Lesefortschritt).
    case filesUnread     = "FilesUnread"
    case filesFavorites  = "FilesFavorites"
    case filesArchive    = "FilesArchive"

    var id: String { rawValue }

    /// Unteransicht innerhalb einer Gruppe, unabhängig von Seiten/Videos/Audio.
    enum Kind { case `continue`, unread, favorites, archive }

    /// Zu welcher obersten Gruppe dieser Filter gehört (UI-Gruppierung).
    var group: ContentGroup {
        switch self {
        case .pagesContinue, .pagesUnread, .pagesFavorites, .pagesArchive:     return .pages
        case .videosContinue, .videosUnread, .videosFavorites, .videosArchive: return .videos
        case .audioContinue, .audioUnread, .audioFavorites, .audioArchive:     return .audio
        case .filesUnread, .filesFavorites, .filesArchive:                     return .files
        }
    }

    var kind: Kind {
        switch self {
        case .pagesContinue, .videosContinue, .audioContinue:    return .continue
        case .pagesUnread, .videosUnread, .audioUnread, .filesUnread:             return .unread
        case .pagesFavorites, .videosFavorites, .audioFavorites, .filesFavorites: return .favorites
        case .pagesArchive, .videosArchive, .audioArchive, .filesArchive:         return .archive
        }
    }

    /// Ob dieser Filter angefangene, aber nicht fertig gelesene/geschaute/
    /// gehörte Inhalte listet (Weiterlesen/-schauen/-hören) – siehe `fetchForFilter`.
    var isContinue: Bool { kind == .continue }

    var label: String {
        switch self {
        case .pagesContinue:   return L("articleList.filter.continueReading")
        case .pagesUnread:     return L("articleList.filter.unread")
        case .videosContinue:  return L("articleList.filter.continueWatching")
        case .videosUnread:    return L("articleList.filter.unseen")
        case .audioContinue:   return L("articleList.filter.continueListening")
        case .audioUnread:     return L("articleList.filter.unheard")
        case .filesUnread:     return L("articleList.filter.unopened")
        case .pagesFavorites, .videosFavorites, .audioFavorites, .filesFavorites: return L("articleList.filter.favorites")
        case .pagesArchive, .videosArchive, .audioArchive, .filesArchive:         return L("articleList.filter.archive")
        }
    }

    var systemImage: String {
        switch self {
        case .pagesContinue:   return "book.pages"
        case .pagesUnread:     return "tray.full"
        case .videosContinue:  return "play.circle"
        case .videosUnread:    return "play.rectangle"
        case .audioContinue:   return "headphones.circle"
        case .audioUnread:     return "headphones"
        case .filesUnread:     return "folder"
        case .pagesFavorites, .videosFavorites, .audioFavorites, .filesFavorites: return "star"
        case .pagesArchive, .videosArchive, .audioArchive, .filesArchive:         return "archivebox"
        }
    }

    /// Wert den der Server für diesen Filter verwendet (defaultView-Setting),
    /// identisch zur Web-Oberfläche (siehe App.vue/SettingsController.php in
    /// merlin-nextcloud) und zu `ArticleFilter.serverValue` (Kotlin).
    var serverValue: String {
        switch self {
        case .pagesContinue:   return "pages-continue"
        case .pagesUnread:     return "pages-unread"
        case .pagesFavorites:  return "pages-favorites"
        case .pagesArchive:    return "pages-archived"
        case .videosContinue:  return "videos-continue"
        case .videosUnread:    return "videos-unread"
        case .videosFavorites: return "videos-favorites"
        case .videosArchive:   return "videos-archived"
        case .audioContinue:   return "audio-continue"
        case .audioUnread:     return "audio-unread"
        case .audioFavorites:  return "audio-favorites"
        case .audioArchive:    return "audio-archived"
        case .filesUnread:     return "files-unread"
        case .filesFavorites:  return "files-favorites"
        case .filesArchive:    return "files-archived"
        }
    }

    /// Aus Server-Wert (z.B. "pages-unread", "audio-favorites") in iOS-Filter konvertieren.
    static func fromServerValue(_ value: String) -> ArticleFilter {
        if let match = allCases.first(where: { $0.serverValue == value }) { return match }
        switch value {
        // Legacy-Werte aus der Zeit vor der Pages/Videos-Aufteilung.
        case "favorites":        return .pagesFavorites
        case "video":            return .videosUnread
        default:                 return .pagesUnread
        }
    }

    /// Ob `article` in diesem Filter erscheint (ohne Tag-Filter). Gemeinsame
    /// Grundlage für `ArticlesViewModel.shouldHide` und den Offline-Cache
    /// (`ArticleCacheService.matches`), spiegelt `fetchForFilter`.
    func matches(_ article: Article) -> Bool {
        guard ContentGroup(article: article) == group else { return false }
        switch kind {
        case .continue:
            let progress = article.scrollProgress ?? 0
            return !article.isArchived && progress > 0 && progress < 1
        case .unread:    return !article.isArchived
        // Bewusst OHNE isArchived-Bedingung: Favoriten unabhängig vom Archiv-Status.
        case .favorites: return article.isFavorite
        case .archive:   return article.isArchived
        }
    }

    /// Wie `matches(_:)`, berücksichtigt aber zusätzlich die Einzel-Tag-Ansicht:
    /// Ist `tagIds` gesetzt (der gewählte Tag plus seine Unter-Tags, siehe
    /// `TagTree.scope(of:)`), zählt der Filter selbst nicht (siehe
    /// `ArticlesViewModel.fetchForFilter`), sondern nur, ob der Artikel einen
    /// dieser Tags trägt und ob archivierte Artikel eingeblendet sind. Einzige
    /// Regel für Listenpflege im ViewModel und den Offline-Cache.
    func matches(_ article: Article, tagIds: Set<Int>?, showArchivedForTag: Bool) -> Bool {
        guard let tagIds else { return matches(article) }
        guard article.tags.contains(where: { tagIds.contains($0.id) }) else { return false }
        return showArchivedForTag || !article.isArchived
    }
}

@MainActor
@Observable
final class ArticlesViewModel {

    // MARK: – Init

    init() {
        // Evict stale cache entries (archived > 24 h ago) once per app launch.
        Task {
            await ArticleCacheService.shared.evict()
            await PDFCacheService.shared.prune(olderThanDays: PreferencesStore.shared.cacheRetentionDays)
        }
        // Retroactively prefetch images for all currently cached unread articles
        // so offline reading works immediately, even for articles from prior sessions.
        Task.detached(priority: .background) {
            let cached = await ArticleCacheService.shared.loadAllCached()
            await ImageCacheService.shared.prefetch(for: cached)
        }
        // When the NWPathMonitor fires a drain (connectivity restored between loads),
        // reload so the UI reflects the server-reconciled state.
        OfflineMutationQueue.shared.onDrained = { [weak self] in
            await self?.load()
        }
        // Touch the highlight- and settings-sync queues so their NWPathMonitors
        // start at launch — otherwise a "needs sync" flag left over from a
        // previous offline session would only get retried after the *next*
        // local edit, instead of as soon as connectivity returns.
        _ = OfflineHighlightQueue.shared
        _ = SettingsSyncQueue.shared
        _ = ProgressSyncQueue.shared
        _ = ProgressSyncQueue.media
    }

    // MARK: – State

    /// Whether the current article list was served from the local cache
    /// (i.e. the device is offline).
    private(set) var isOffline = false

    /// `true`, solange `articles` der gespeicherte Stand ist und der Server
    /// noch nicht geantwortet hat (Kaltstart). Der Reader überschreibt dann
    /// keine Leseposition, die sich nicht bewegt hat.
    private(set) var isShowingCachedList = false

    var articles: [Article] = []
    /// Zählt Aktualisierungen, die neue Artikel in die offene Ansicht bringen;
    /// die Kartenansicht schiebt sie dann animiert ein.
    private(set) var newArticlesRevision = 0
    var selectedFilter: ArticleFilter = PreferencesStore.shared.defaultFilter
    var searchQuery: String = ""
    var isLoading = false
    var error: String? = nil
    /// Startet mit dem letzten bekannten Stand, damit das Seitenmenü auch
    /// offline (Kaltstart ohne Verbindung) Zähler zeigt; jede Änderung wird
    /// wieder gespeichert.
    var counts = PreferencesStore.shared.cachedCounts ?? ArticleCounts() {
        didSet { PreferencesStore.shared.cachedCounts = counts }
    }

    /// Nachladen älterer Artikel beim Runterscrollen (Card- und Listenansicht).
    /// `true`, solange der Server die letzte Seite voll geliefert hat.
    private(set) var hasMoreArticles = false
    private(set) var isLoadingMore = false
    /// Letztes Nachladen schlug fehl – die Liste zeigt dann „Erneut versuchen“
    /// statt automatisch weiter zu laden.
    private(set) var loadMoreFailed = false

    /// Tag-IDs, deren Artikel aus der Liste ausgeblendet werden.
    /// Wird automatisch in UserDefaults persistiert.
    var excludedTagIds: Set<Int> = PreferencesStore.shared.excludedTagIds {
        didSet { PreferencesStore.shared.excludedTagIds = excludedTagIds }
    }

    // MARK: – Undo stack

    /// The last reversible action.  Replaced on every new mutation, cleared after undo.
    private(set) var lastUndoableAction: UndoableAction? = nil
    /// Toast shown after a successful undo ("Rückgängig: Archivieren")
    var undoToast: String? = nil
    /// Confirmation banner after a user-initiated archive/unarchive, with an
    /// inline undo button (more discoverable than shake-to-undo).
    var archiveToast: String? = nil
    /// Guards the auto-clear against racing a newer toast of the same kind.
    private var archiveToastToken = UUID()

    var canUndo: Bool { lastUndoableAction != nil }

    /// Shows the archive confirmation and auto-clears it after 4 s — long
    /// enough to reach the inline undo button.
    private func showArchiveToast(_ message: String) {
        archiveToast = message
        let token = UUID()
        archiveToastToken = token
        Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if archiveToastToken == token { archiveToast = nil }
        }
    }

    /// Reverses the last recorded action and reloads the list.
    func undo() async {
        guard let action = lastUndoableAction else { return }
        lastUndoableAction = nil   // consume immediately so double-shake is a no-op
        archiveToast = nil         // the confirmation is obsolete once undone

        switch action.kind {
        case .toggleFavorite: await toggleFavorite(action.article, recordUndo: false)
        case .toggleArchive:  await toggleArchive(action.article,  recordUndo: false)
        }

        // Always reload so the article list reflects the reverted server state.
        await load()

        undoToast = action.description
        // Auto-clear toast after 2.5 s
        Task {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            undoToast = nil
        }
    }

    // MARK: – Computed

    var filteredArticles: [Article] {
        var result = articles

        // Artikel mit ausgeblendeten Tags entfernen – aber nicht in der
        // Einzel-Tag-Ansicht: wer explizit einen Tag öffnet, will dessen
        // Artikel sehen, auch wenn der Tag im Tag-Filter ausgeblendet ist.
        // Ein ausgeblendeter Tag blendet auch seine Unter-Tags aus.
        if selectedTagId == nil, !excludedTagIds.isEmpty {
            let hidden = hiddenTagIds
            result = result.filter { article in
                article.tags.allSatisfy { !hidden.contains($0.id) }
            }
        }

        guard !searchQuery.isEmpty else { return result }
        let q = searchQuery.lowercased()
        return result.filter {
            $0.displayTitle.lowercased().contains(q) ||
            ($0.excerpt?.lowercased().contains(q) ?? false) ||
            ($0.siteName?.lowercased().contains(q) ?? false)
        }
    }

    /// Schaltet den Exclusion-Filter für einen Tag um.
    func toggleTagExclusion(_ tagId: Int) {
        if excludedTagIds.contains(tagId) {
            excludedTagIds.remove(tagId)
        } else {
            excludedTagIds.insert(tagId)
        }
    }

    // MARK: – Load

    /// Artikel pro Server-Abruf (Erstladen und jedes Nachladen).
    static let pageSize = 50

    /// Laufender Netzwerkabruf von `load()`; wird von `continueOffline()` abgebrochen.
    private var fetchTask: Task<(page: ArticlePage, counts: ArticleCounts), Error>?
    private var loadMoreTask: Task<Void, Never>?
    /// Wird bei jedem `load()` erhöht, damit ein noch laufendes Nachladen
    /// für eine alte Ansicht seine Seite verwirft statt sie anzuhängen.
    private var loadGeneration = 0
    /// Server-Offset für die nächste Seite. Nur in „Weiterlesen“ relevant,
    /// wo client-seitig gefiltert wird – sonst ist `articles.count` der Offset,
    /// siehe `nextOffset`. Lesbar für die Liste, damit sie auch nach einer
    /// Seite ohne neue sichtbare Artikel weiter nachlädt.
    private(set) var rawOffset = 0
    /// Ansicht, für die `articles` geladen wurde. Ein Reload derselben Ansicht
    /// (Pull-to-Refresh, Rückkehr aus dem Hintergrund, Undo) holt so viele
    /// Artikel wie schon nachgeladen waren, statt die Liste auf die erste
    /// Seite zu kürzen.
    private var loadedViewKey: String?

    private var currentViewKey: String {
        "\(selectedFilter.rawValue)|\(selectedTagId.map { String($0) } ?? "-")|\(showArchivedInTagView)"
    }

    /// Eine Server-Seite: die (ggf. client-seitig gefilterten) Artikel und
    /// wie viele der Server geliefert hat – daran hängt, ob es weitere gibt.
    private struct ArticlePage {
        let articles: [Article]
        let rawCount: Int
    }

    /// Bricht einen hängenden Ladevorgang ab, damit `load()` sofort auf den
    /// lokalen Cache zurückfällt (Splash-Screen: "Im Offlinemodus starten?").
    func continueOffline() {
        fetchTask?.cancel()
    }

    /// Leert die Liste nach dem Abmelden, damit keine Artikel des bisherigen
    /// Kontos im Speicher stehen bleiben (der Cache auf der Platte wird in
    /// den Einstellungen gelöscht).
    func resetAfterLogout() {
        prefetchTask?.cancel()
        loadMoreTask?.cancel()
        loadGeneration += 1
        articles = []
        counts = ArticleCounts()
        allTags = []
        PreferencesStore.shared.clearCachedListMeta()
        selectedTagId = nil
        lastUndoableAction = nil
        error = nil
        isLoading = false
        isLoadingMore = false
        hasMoreArticles = false
        loadMoreFailed = false
        isOffline = false
        isShowingCachedList = false
        rawOffset = 0
        loadedViewKey = nil
    }

    func load() async {
        // Ohne Anmeldung gibt es nichts zu laden und nichts zu melden.
        guard CredentialsStore.shared.isConfigured else { return }
        prefetchTask?.cancel()
        loadMoreTask?.cancel()
        loadGeneration += 1
        isLoadingMore = false
        loadMoreFailed = false
        isLoading = true
        error = nil
        let filter = selectedFilter
        let viewKey = currentViewKey
        let alreadyLoaded = loadedViewKey == viewKey
            ? (filter.kind == .continue && selectedTagId == nil ? rawOffset : articles.count)
            : 0
        let limit = max(Self.pageSize, alreadyLoaded)
        let generation = loadGeneration

        // Noch nichts zu sehen (Kaltstart): erst den gespeicherten Stand zeigen,
        // der Server aktualisiert danach. Damit wartet auch der Splash nicht
        // mehr auf das Netz.
        var shownFromCache: [Article] = []
        if articles.isEmpty {
            let cached = await ArticleCacheService.shared.loadFiltered(
                filter: filter, tagIds: selectedTagScope, showArchivedForTag: showArchivedInTagView)
            guard generation == loadGeneration else { return }
            if !cached.isEmpty {
                shownFromCache = Array(sortedForFilter(filter, cached).prefix(limit))
                articles = shownFromCache
                isShowingCachedList = true
            }
        }

        let task = Task { [self] in
            let page = try await fetchForFilter(filter, limit: limit, offset: 0)
            let newCounts = try await MerlinAPI.shared.getCounts()
            return (page: page, counts: newCounts)
        }
        fetchTask = task
        do {
            let result  = try await task.value
            // Ein neueres `load()` ist unterwegs und setzt Liste und Status selbst.
            guard generation == loadGeneration else { return }
            counts      = result.counts
            // Was während des Abrufs an der Cache-Liste geändert wurde, gilt
            // weiter: die Antwort kann noch den Stand davor enthalten.
            let cachedById = Dictionary(shownFromCache.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let current = Dictionary(articles.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let fetched = result.page.articles.compactMap { article -> Article? in
                guard let cached = cachedById[article.id] else { return article }
                guard let shown = current[article.id] else { return nil }
                // `==` vergleicht Archiv- und Favoritenstatus nicht.
                let changed = shown != cached || shown.isArchived != cached.isArchived
                    || shown.favoritedAt != cached.favoritedAt
                return changed ? shown : article
            }
            if loadedViewKey == viewKey || !shownFromCache.isEmpty, !articles.isEmpty {
                let known = Set(articles.map(\.id))
                if fetched.contains(where: { !known.contains($0.id) }) { newArticlesRevision += 1 }
            }
            articles    = fetched
            isShowingCachedList = false
            isOffline   = false
            rawOffset       = result.page.rawCount
            hasMoreArticles = result.page.rawCount >= limit
            loadedViewKey   = viewKey
            // Persist to cache so offline reads work later.
            await ArticleCacheService.shared.upsert(fetched)
            // Vollständige Ungelesen-Liste: anderswo Archiviertes/Gelöschtes aus
            // dem Cache nehmen, damit es beim nächsten Start nicht kurz auftaucht.
            if selectedTagId == nil, filter.kind == .unread, result.page.rawCount < limit,
               OfflineMutationQueue.shared.isEmpty {
                await ArticleCacheService.shared.removeMissing(
                    filter: filter, serverIds: Set(result.page.articles.map(\.id)))
            }
            prefetchImages(for: fetched)
            startProcessingListenerIfNeeded()
            // Replay any mutations that were queued while offline.
            await OfflineMutationQueue.shared.drain()
            Task { await OfflineAudioStore.shared.reconcile() }
        } catch {
            guard generation == loadGeneration else { return }
            isShowingCachedList = false
            // Offline gibt es nichts nachzuladen – der Cache liefert alles auf einmal.
            hasMoreArticles = false
            loadedViewKey   = nil
            // Network failed – serve from the local cache if available.
            let cached = await ArticleCacheService.shared.loadFiltered(
                filter: selectedFilter, tagIds: selectedTagScope, showArchivedForTag: showArchivedInTagView)
            if !cached.isEmpty {
                articles  = cached
                isOffline = true
                // Don't overwrite `counts` – keep whatever we have from the last online session.
            } else if task.isCancelled {
                // Vom Nutzer abgebrochen (Offlinemodus) und kein Cache vorhanden:
                // leere Liste statt Fehler-Alert "abgebrochen".
                isOffline = true
            } else {
                isOffline       = false
                self.error = error.localizedDescription
            }
        }
        isLoading = false
    }

    /// Wird von den Zeilen der Card- und Listenansicht beim Erscheinen
    /// aufgerufen: nähert sich der Nutzer dem Ende der Liste, wird die
    /// nächste Seite älterer Artikel geholt.
    func loadMoreIfNeeded(currentItem article: Article) {
        let visible = filteredArticles
        guard let idx = visible.firstIndex(where: { $0.id == article.id }),
              idx >= visible.count - 5 else { return }
        loadMore()
    }

    /// Holt die nächste Seite. Mehrfachaufrufe während eines laufenden
    /// Abrufs sind ein No-op; nach einem Fehler nur noch über `retryLoadMore()`.
    func loadMore() {
        guard hasMoreArticles, !isLoading, !isLoadingMore, !loadMoreFailed, !isOffline else { return }
        isLoadingMore = true
        let generation = loadGeneration
        let filter = selectedFilter
        let offset = nextOffset
        loadMoreTask = Task { [self] in
            do {
                let page = try await fetchForFilter(filter, limit: Self.pageSize, offset: offset)
                guard generation == loadGeneration else { return }
                let known = Set(articles.map(\.id))
                let fresh = page.articles.filter { !known.contains($0.id) }
                articles = sortedForFilter(filter, articles + fresh)
                rawOffset += page.rawCount
                hasMoreArticles = page.rawCount >= Self.pageSize
                isLoadingMore = false
                await ArticleCacheService.shared.upsert(fresh)
                Task.detached(priority: .utility) {
                    await ImageCacheService.shared.prefetch(for: fresh)
                }
                startProcessingListenerIfNeeded()
            } catch {
                guard generation == loadGeneration else { return }
                isLoadingMore = false
                if !Task.isCancelled { loadMoreFailed = true }
            }
        }
    }

    func retryLoadMore() {
        loadMoreFailed = false
        loadMore()
    }

    /// Offset der nächsten Server-Seite. Außerhalb von „Weiterlesen“ deckt
    /// sich `articles` 1:1 mit der Server-Abfrage; ein archivierter oder
    /// gelöschter Artikel fehlt dann auch auf dem Server, die Zahl der
    /// geladenen Artikel ist also der richtige Offset und nichts wird
    /// übersprungen. Doppelte (z. B. noch nicht synchronisierte Offline-
    /// Änderungen) fängt der ID-Abgleich in `loadMore()` ab.
    private var nextOffset: Int {
        selectedTagId == nil && selectedFilter.kind == .continue ? rawOffset : articles.count
    }

    private func fetchForFilter(_ filter: ArticleFilter, limit: Int, offset: Int) async throws -> ArticlePage {
        if let tagId = selectedTagId {
            // In der Einzel-Tag-Ansicht blendet `showArchivedInTagView` archivierte
            // Artikel standardmäßig aus (sonst mischt der Server Archiv + Aktiv,
            // da `isArchived` beim Tag-Filter sonst gar nicht gesetzt wird).
            let fetched = try await MerlinAPI.shared.getArticles(
                isArchived: showArchivedInTagView ? nil : false, tagId: tagId,
                limit: limit, offset: offset)
            return ArticlePage(articles: fetched, rawCount: fetched.count)
        }
        let contentType = filter.group.contentType
        let fetched: [Article]
        switch filter.kind {
        case .continue:
            // Angefangene, aber weder fertig gelesene/geschaute noch archivierte
            // Inhalte – nutzt den bereits geräteübergreifend synchronisierten
            // `scrollProgress` (siehe ProgressSyncQueue), keine eigene Server-Anfrage.
            let raw = try await MerlinAPI.shared.getArticles(
                isArchived: false, contentType: contentType, limit: limit, offset: offset)
            let started = raw.filter { article in
                guard let progress = article.scrollProgress else { return false }
                return progress > 0 && progress < 1
            }
            return ArticlePage(articles: sortedForFilter(filter, started), rawCount: raw.count)
        case .unread:
            fetched = try await MerlinAPI.shared.getArticles(
                isArchived: false, contentType: contentType, limit: limit, offset: offset)
        case .favorites:
            // Bewusst OHNE isArchived-Filter: Favoriten sollen unabhängig vom
            // Archiv-Status angezeigt werden.
            fetched = try await MerlinAPI.shared.getArticles(
                isFavorite: true, contentType: contentType, limit: limit, offset: offset)
        case .archive:
            fetched = try await MerlinAPI.shared.getArticles(
                isArchived: true, contentType: contentType, limit: limit, offset: offset)
        }
        return ArticlePage(articles: sortedForFilter(filter, fetched), rawCount: fetched.count)
    }

    /// Client-seitige Sortierung je Ansicht. Favoriten chronologisch nach
    /// Favorisierungszeitpunkt, Archiv nach Archivierungszeitpunkt (der Server
    /// sortiert bereits so, hier abgesichert), „Weiterlesen“ nach zuletzt
    /// gelesen. Auch auf die zusammengeführte Liste nach dem Nachladen
    /// angewendet, damit eine neue Seite nicht außer der Reihe landet.
    private func sortedForFilter(_ filter: ArticleFilter, _ list: [Article]) -> [Article] {
        guard selectedTagId == nil else { return list }
        switch filter.kind {
        case .continue:
            return list.sorted { ($0.scrollUpdatedAt ?? 0) > ($1.scrollUpdatedAt ?? 0) }
        case .favorites:
            return list.sorted { ($0.favoritedAt ?? "") > ($1.favoritedAt ?? "") }
        case .archive:
            return list.sorted { ($0.archivedAt ?? "") > ($1.archivedAt ?? "") }
        case .unread:
            return list
        }
    }

    // MARK: – Tags

    /// Wie `counts`: startet mit dem letzten bekannten Stand und wird bei
    /// jeder Änderung gespeichert, damit Tags auch offline sichtbar sind.
    var allTags: [Tag] = PreferencesStore.shared.cachedTags ?? [] {
        didSet { PreferencesStore.shared.cachedTags = allTags }
    }
    var selectedTagId: Int? = nil

    /// Blendet archivierte Artikel innerhalb der Einzel-Tag-Ansicht ein/aus
    /// (Menüpunkt „Archivierte ausblenden“ im Zahnrad-Menü der
    /// `ArticleListView`). Standard `true` wie in merlin-nextcloud: Ein Tag
    /// zeigt alle seine Artikel, archivierte sind in Zeile/Karte markiert und
    /// abgeblendet. Die Wahl bleibt über Tag-Wechsel und Neustarts erhalten.
    var showArchivedInTagView: Bool = !PreferencesStore.shared.hideArchivedInTagView {
        didSet { PreferencesStore.shared.hideArchivedInTagView = !showArchivedInTagView }
    }

    var selectedTagName: String? {
        guard let id = selectedTagId else { return nil }
        return allTags.first(where: { $0.id == id })?.name
    }

    /// Baumansicht der Tags (verschachtelte Tags, `Tag.parentId`).
    var tagTree: TagTree { TagTree(allTags) }

    /// Was die Einzel-Tag-Ansicht umfasst: der gewählte Tag plus seine
    /// Unter-Tags (der Server filtert `tagId` genauso). `nil` = keine Tag-Ansicht.
    var selectedTagScope: Set<Int>? {
        selectedTagId.map { tagTree.scope(of: $0) }
    }

    /// Ausgeblendete Tags samt ihren Unter-Tags.
    var hiddenTagIds: Set<Int> {
        guard !excludedTagIds.isEmpty else { return [] }
        let tree = tagTree
        return excludedTagIds.reduce(into: Set<Int>()) { $0.formUnion(tree.scope(of: $1)) }
    }

    func loadTags() async {
        // Offline bleibt der bisherige (ggf. gespeicherte) Stand stehen,
        // statt die Tags zu leeren.
        if let tags = try? await MerlinAPI.shared.getTags() {
            allTags = tags
        }
    }

    /// Hängt einen Tag samt Unter-Tags unter `parentId` (`nil` = oberste
    /// Ebene) und lädt danach Tags und Liste neu, weil sich der Umfang einer
    /// gerade geöffneten Tag-Ansicht ändern kann.
    func moveTag(_ tagId: Int, under parentId: Int?) async {
        guard tagTree.canMove(tagId, under: parentId) else { return }
        do {
            _ = try await MerlinAPI.shared.moveTag(id: tagId, parentId: parentId)
        } catch {
            self.error = error.localizedDescription
            return
        }
        await loadTags()
        if selectedTagId != nil { await load() }
    }

    /// Benennt einen Tag um und zieht den neuen Namen in Tag-Liste, geladenen
    /// Artikeln und Offline-Cache nach. Tag-Namen sind im ganzen Baum
    /// eindeutig: Ein schon vorhandener Name wird vorab abgelehnt. Liefert die
    /// Fehlermeldung für den Alert, `nil` bei Erfolg. Kein Offline-Queueing.
    func renameTag(_ tag: Tag, to name: String) async -> String? {
        let newName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newName.isEmpty, newName != tag.name else { return nil }
        if allTags.contains(where: { $0.id != tag.id && $0.name.caseInsensitiveCompare(newName) == .orderedSame }) {
            return L("navigationMenu.renameTag.nameExists")
        }
        let finalName: String
        do {
            finalName = try await MerlinAPI.shared.renameTag(id: tag.id, name: newName).name
        } catch {
            return error.localizedDescription
        }

        if let index = allTags.firstIndex(where: { $0.id == tag.id }) {
            allTags[index].name = finalName
        }
        var changed: [Article] = []
        for index in articles.indices {
            guard let tagIndex = articles[index].tags.firstIndex(where: { $0.id == tag.id }) else { continue }
            articles[index].tags[tagIndex].name = finalName
            changed.append(articles[index])
        }
        if !changed.isEmpty {
            await ArticleCacheService.shared.upsert(changed)
        }
        return nil
    }

    /// Löscht einen Tag (samt Unter-Tags) auf dem Server und entfernt ihn
    /// anschließend lokal: aus der Tag-Liste, dem Tag-Filter und von allen
    /// geladenen Artikeln. War der Tag gerade geöffnet, geht es zurück zur
    /// normalen Liste. Kein Offline-Queueing: ohne Verbindung gibt es eine
    /// Fehlermeldung und nichts ändert sich.
    func deleteTag(_ tag: Tag) async {
        let deletedIds: Set<Int>
        do {
            deletedIds = Set(try await MerlinAPI.shared.deleteTag(id: tag.id))
        } catch {
            self.error = error.localizedDescription
            return
        }

        allTags.removeAll { deletedIds.contains($0.id) }
        excludedTagIds.subtract(deletedIds)
        var changed: [Article] = []
        for index in articles.indices where articles[index].tags.contains(where: { deletedIds.contains($0.id) }) {
            articles[index].tags.removeAll { deletedIds.contains($0.id) }
            changed.append(articles[index])
        }
        if !changed.isEmpty {
            await ArticleCacheService.shared.upsert(changed)
        }

        if let selected = selectedTagId, deletedIds.contains(selected) {
            await selectTag(nil)
        }
    }

    func selectTag(_ tagId: Int?) async {
        selectedTagId = tagId
        await load()
    }

    // MARK: – Add

    @discardableResult
    func addArticle(url: String, tagIds: [Int] = [], checkSupport: Bool = true) async throws -> Article {
        let article = try await MerlinAPI.shared.createArticle(url: url, tagIds: tagIds, checkSupport: checkSupport)
        StatsService.shared.reportLocation(articleId: article.id, eventType: "save")
        articles.insert(article, at: 0)
        newArticlesRevision += 1
        // Kategorie steht erst nach der (async) Extraktion fest - optimistisch als
        // Seite zählen, der nächste Server-Fetch korrigiert bei Bedarf.
        counts.pages.total += 1
        await ArticleCacheService.shared.upsert(article)
        prefetchImages(for: [article])
        startProcessingListenerIfNeeded()
        return article
    }

    /// Retries extraction for an article that got stuck without content
    /// (server-side extraction failed once and gave up, e.g. because of a
    /// transient network error while fetching the source URL). Called from
    /// the "no content" empty state in `ArticleReaderView`.
    func retryExtraction(_ article: Article) async {
        guard let refreshed = try? await MerlinAPI.shared.retryExtraction(article.id) else { return }
        applyUpdate(refreshed)
        await ArticleCacheService.shared.upsert(refreshed)
        startProcessingListenerIfNeeded()
    }

    // MARK: – Processing listener

    /// Stored handle for the active image prefetch task.
    private var prefetchTask: Task<Void, Never>?

    /// Persists all images (hero, content) for the given articles to
    /// disk via `ImageCacheService`.  Supersedes the old `URLCache`-based
    /// thumbnail warm-up.
    private func prefetchImages(for articles: [Article]) {
        prefetchTask?.cancel()
        prefetchTask = Task.detached(priority: .utility) {
            await ImageCacheService.shared.prefetch(for: articles)
        }
    }

    /// Stored handle for the active polling task.
    /// Prevents duplicate concurrent tasks when called multiple times.
    private var processingListenerTask: Task<Void, Never>?

    /// Polls the server every 2 seconds until every article that shows a
    /// loading spinner has finished processing.  Any existing listener is
    /// cancelled before a new one starts so there is never more than one
    /// polling loop running at a time.
    ///
    /// Polling is used instead of SSE here because the SSE endpoint holds
    /// the HTTP connection open for up to 55 s, which means the client gets
    /// no update until the server closes the stream — effectively delaying
    /// the spinner removal by up to a minute on slow or misconfigured
    /// proxies.  Polling every 2 s is simpler, always reliable, and the
    /// extra API traffic is negligible (a few lightweight GET requests per
    /// article save).
    func startProcessingListenerIfNeeded() {
        guard articles.contains(where: { $0.isProcessing }) else { return }
        processingListenerTask?.cancel()
        processingListenerTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled && self.articles.contains(where: { $0.isProcessing }) {
                // Wait before each poll so the server has time to start
                // extraction and so we don't hammer the API on every loop tick.
                try? await Task.sleep(nanoseconds: 2_000_000_000)  // 2 s
                guard !Task.isCancelled else { break }
                for id in self.articles.filter({ $0.isProcessing }).map({ $0.id }) {
                    if let refreshed = try? await MerlinAPI.shared.getArticle(id) {
                        self.applyUpdate(refreshed)
                        // Cache the now-complete article (includes extracted content).
                        await ArticleCacheService.shared.upsert(refreshed)
                        await ImageCacheService.shared.prefetch(for: [refreshed])
                    }
                }
            }
            self.processingListenerTask = nil
        }
    }

    // MARK: – Mutations

    /// Renames a file entry (file in Nextcloud and entry title). Returns an
    /// error message for the rename alert, nil on success.
    func renameFile(_ article: Article, to name: String) async -> String? {
        do {
            let updated = try await MerlinAPI.shared.renameFile(article.id, to: name)
            applyListMembership(updated)
            await ArticleCacheService.shared.upsert(updated)
            return nil
        } catch MerlinAPIError.serverError(409) {
            return L("fileRename.errorExists")
        } catch {
            return error.localizedDescription
        }
    }

    func toggleFavorite(_ article: Article, recordUndo: Bool = true) async {
        if recordUndo { lastUndoableAction = UndoableAction(kind: .toggleFavorite, article: article) }

        // Optimistic update — also reconciles list membership for the active
        // filter, e.g. un-favoriting while viewing "Favoriten" hides the row
        // immediately instead of leaving a stale entry until the next reload.
        var optimistic = article
        optimistic.setFavorite(!article.isFavorite)
        applyListMembership(optimistic)
        HapticFeedback.lightTap()

        do {
            let updated = try await MerlinAPI.shared.toggleFavorite(article.id)
            applyListMembership(updated)
            await ArticleCacheService.shared.upsert(updated)
        } catch {
            if isNetworkError(error) {
                // Keep optimistic state; sync when back online. Persist the
                // optimistic article to the offline cache too, so relaunching
                // the app while still offline shows the pending state instead
                // of the stale server state from before the toggle.
                await ArticleCacheService.shared.upsert(optimistic)
                OfflineMutationQueue.shared.enqueue(
                    PendingMutation(articleId: article.id, kind: .toggleFavorite))
            } else {
                // Real server error: roll back, restoring the row if the
                // optimistic update had hidden it from the current filter.
                reinsertIfMissing(article)
                self.error = error.localizedDescription
            }
        }
    }

    func toggleArchive(_ article: Article, recordUndo: Bool = true) async {
        if recordUndo { lastUndoableAction = UndoableAction(kind: .toggleArchive, article: article) }

        // Optimistic update: flip the state immediately before the network call.
        let willBeArchived = !article.isArchived
        var optimistic = article
        optimistic.isArchived = willBeArchived
        optimistic.archivedAt = willBeArchived ? ISO8601DateFormatter().string(from: Date()) : nil
        applyListMembership(optimistic)
        HapticFeedback.mediumTap()

        // Confirmation toast only for user-initiated toggles (undo() calls with
        // recordUndo: false and shows its own "Rückgängig: …" toast instead).
        if recordUndo {
            showArchiveToast(willBeArchived
                ? L("articleList.archiveToast.archived")
                : L("articleList.archiveToast.unarchived"))
        }

        do {
            let updated = try await MerlinAPI.shared.toggleArchive(article.id)
            if updated.isArchived {
                StatsService.shared.reportLocation(articleId: updated.id, eventType: "archive")
            }
            // Reconcile with the server's authoritative response.
            applyListMembership(updated)
            // archivedAt is now set on the server – upsert so the cache records
            // the timestamp and eviction works correctly.
            await ArticleCacheService.shared.upsert(updated)
            if updated.isArchived {
                // Evict images immediately – archived articles won't be read offline.
                await ImageCacheService.shared.evict(articleId: updated.id)
            }
            await refreshCounts()
        } catch {
            if isNetworkError(error) {
                // Keep optimistic state; sync when back online. Persist the
                // optimistic article to the offline cache too, so relaunching
                // the app while still offline shows the pending state instead
                // of the stale server state from before the toggle.
                await ArticleCacheService.shared.upsert(optimistic)
                OfflineMutationQueue.shared.enqueue(
                    PendingMutation(articleId: article.id, kind: .toggleArchive,
                                    context: StatsService.shared.context()))
            } else {
                // Real server error: roll back, restoring the row if the
                // optimistic update had hidden it from the current filter.
                reinsertIfMissing(article)
                self.error = error.localizedDescription
            }
        }
    }

    /// Applies `article` and reconciles its membership in the currently
    /// visible list: rows the active filter would hide are removed right
    /// away — mirrors the server-side filtering in `fetchForFilter` /
    /// `ArticleCacheService.matches`, so optimistic updates and
    /// server-reconciled updates behave identically.
    private func applyListMembership(_ article: Article) {
        if shouldHide(article) {
            articles.removeAll { $0.id == article.id }
        } else {
            applyUpdate(article)
        }
    }

    /// Whether `article` would be hidden by the visible list (active filter,
    /// or the single-tag view with its archive toggle). Shared by
    /// `applyListMembership` (to drop rows optimistically) and
    /// `reinsertIfMissing` (to decide whether a rolled-back row needs
    /// restoring).
    private func shouldHide(_ article: Article) -> Bool {
        !selectedFilter.matches(article, tagIds: selectedTagScope, showArchivedForTag: showArchivedInTagView)
    }

    /// Restores `article` to the list — in roughly sorted position — if the
    /// active filter would show it and it isn't currently present. Used to
    /// undo an optimistic removal when the server call ultimately fails with
    /// a real (non-network) error; without this, `applyUpdate` alone is a
    /// no-op for rows that were already removed, leaving them stuck hidden
    /// until the next full reload.
    private func reinsertIfMissing(_ article: Article) {
        guard !shouldHide(article) else { return }
        guard !articles.contains(where: { $0.id == article.id }) else {
            applyUpdate(article)
            return
        }
        let idx: Int
        if selectedTagId == nil, selectedFilter.kind == .archive {
            idx = articles.firstIndex { ($0.archivedAt ?? "") < (article.archivedAt ?? "") } ?? articles.endIndex
        } else if selectedTagId == nil, selectedFilter.kind == .continue {
            idx = articles.firstIndex { ($0.scrollUpdatedAt ?? 0) < (article.scrollUpdatedAt ?? 0) } ?? articles.endIndex
        } else {
            idx = articles.firstIndex { $0.createdAt < article.createdAt } ?? articles.endIndex
        }
        articles.insert(article, at: idx)
    }

    func delete(_ article: Article) async {
        // Optimistic removal — mirrors the toggle/archive pattern so the row
        // disappears immediately regardless of connectivity. Remember its
        // index so a real server error can restore it in place.
        let removedIndex = articles.firstIndex { $0.id == article.id }
        if let removedIndex { articles.remove(at: removedIndex) }
        HapticFeedback.heavyTap()

        do {
            try await MerlinAPI.shared.deleteArticle(article.id)
            await ArticleCacheService.shared.remove(id: article.id)
            await ImageCacheService.shared.evict(articleId: article.id)
            if article.isPDF, let pdfURL = URL(string: article.url) {
                await PDFCacheService.shared.remove(pdfURL)
            }
            await refreshCounts()
        } catch {
            if isNetworkError(error) {
                // Keep the optimistic removal and queue the delete for replay
                // once we're back online. Drop it from the offline cache too —
                // otherwise a relaunch while offline would resurrect the row
                // from stale cached data even though it's queued for deletion.
                // (Counts will reconcile via `onDrained` → `load()` once the
                // queue drains; not worth guessing the exact deltas here.)
                await ArticleCacheService.shared.remove(id: article.id)
                await ImageCacheService.shared.evict(articleId: article.id)
                OfflineMutationQueue.shared.enqueue(
                    PendingMutation(articleId: article.id, kind: .delete))
            } else {
                // Real server error: restore the row where it was.
                if let removedIndex {
                    articles.insert(article, at: min(removedIndex, articles.count))
                }
                self.error = error.localizedDescription
            }
        }
    }

    // MARK: – Tag editing

    /// Diffs the article's current tags against `tagIds` and applies adds/removes.
    func setTags(for article: Article, tagIds: Set<Int>) async {
        // Optimistic update: build a patched article with the new tag set.
        let desiredTagObjects = allTags.filter { tagIds.contains($0.id) }
        var optimistic = article
        optimistic.tags = desiredTagObjects
        applyUpdate(optimistic)

        // Diff against server-fresh state rather than the `article` snapshot
        // the caller captured when the tag sheet was opened. That snapshot
        // can go stale (another device, or another mutation on this device,
        // changed the article's tags in the meantime); diffing against it
        // would treat a tag added elsewhere as "should be removed" and wipe
        // it out here. Falls back to the passed-in snapshot when offline.
        let baseline = (try? await MerlinAPI.shared.getArticle(article.id)) ?? article
        let currentIds = Set(baseline.tags.map { $0.id })
        let toAdd    = tagIds.subtracting(currentIds)
        let toRemove = currentIds.subtracting(tagIds)
        do {
            for id in toAdd    { try await MerlinAPI.shared.addTagToArticle(articleId: article.id, tagId: id) }
            for id in toRemove { try await MerlinAPI.shared.removeTagFromArticle(articleId: article.id, tagId: id) }
            // Refresh to pick up server-canonical state.
            if let refreshed = try? await MerlinAPI.shared.getArticle(article.id) {
                applyUpdate(refreshed)
                await ArticleCacheService.shared.upsert(refreshed)
            }
        } catch {
            if isNetworkError(error) {
                // Keep optimistic state; sync when back online. Persist it to
                // the offline cache too, so a relaunch while offline shows the
                // pending tag set instead of the stale server state.
                await ArticleCacheService.shared.upsert(optimistic)
                // Queue the actual delta, not the absolute desired set — see
                // PendingMutation's doc comment. Replay must only touch the
                // tags the user acted on here, never anything added by
                // another client while this device was offline.
                if !toAdd.isEmpty || !toRemove.isEmpty {
                    OfflineMutationQueue.shared.enqueue(
                        PendingMutation(articleId: article.id, kind: .setTags,
                                        addTagIds: Array(toAdd), removeTagIds: Array(toRemove)))
                }
            } else {
                applyUpdate(article)   // roll back
                self.error = error.localizedDescription
            }
        }
        // Reload the master tag list so newly created tags are available for
        // subsequent ArticleTagSheet presentations (Bug #2).
        await loadTags()
    }

    // MARK: – Helpers

    private func applyUpdate(_ updated: Article) {
        if let idx = articles.firstIndex(where: { $0.id == updated.id }) {
            articles[idx] = updated
        }
    }

    private func isNetworkError(_ error: Error) -> Bool {
        if case MerlinAPIError.networkError = error { return true }
        return false
    }

    private func refreshCounts() async {
        if let newCounts = try? await MerlinAPI.shared.getCounts() {
            counts = newCounts
        }
    }
}
