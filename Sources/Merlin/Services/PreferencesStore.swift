import Foundation
#if canImport(MerlinShared)
import MerlinShared
#endif
import SwiftUI

extension Notification.Name {
    /// Posted from ArticleReaderView.onDisappear with the article ID as `object`.
    static let articleProgressDidUpdate = Notification.Name("merlin.articleProgressDidUpdate")
}

// MARK: – Reader appearance types

enum ReaderTheme: String, CaseIterable {
    case auto   = "auto"
    case light  = "light"
    case dark   = "dark"
    case sepia  = "sepia"

    var label: String {
        switch self {
        case .auto:  return L("settings.ios.theme.auto")
        case .light: return L("settings.ios.theme.light")
        case .dark:  return L("settings.ios.theme.dark")
        case .sepia: return L("settings.ios.theme.sepia")
        }
    }

    var systemImage: String {
        switch self {
        case .auto:  return "circle.lefthalf.filled"
        case .light: return "sun.max"
        case .dark:  return "moon"
        case .sepia: return "cup.and.saucer"
        }
    }
}

enum ReaderFont: String, CaseIterable {
    case system    = "system"
    case serif     = "serif"
    case sansSerif = "sansSerif"
    case mono      = "mono"

    var label: String {
        switch self {
        case .system:    return "System"
        case .serif:     return "Serif"
        case .sansSerif: return "Sans"
        case .mono:      return "Monospace"
        }
    }

    var cssValue: String {
        switch self {
        case .system:    return "-apple-system, 'Helvetica Neue', Arial, sans-serif"
        case .serif:     return "Georgia, 'Times New Roman', serif"
        case .sansSerif: return "-apple-system, BlinkMacSystemFont, 'Helvetica Neue', sans-serif"
        case .mono:      return "'SF Mono', Menlo, 'Courier New', monospace"
        }
    }

    /// Wert den der Server für diese Schriftart verwendet.
    var serverValue: String {
        switch self {
        case .system:    return "default"
        case .serif:     return "serif"
        case .sansSerif: return "sans-serif"
        case .mono:      return "monospace"
        }
    }

    /// SwiftUI Font.Design-Äquivalent für native UI-Elemente (Titel, Teaser, Meta).
    var swiftUIDesign: Font.Design {
        switch self {
        case .system:    return .default
        case .serif:     return .serif
        case .sansSerif: return .default
        case .mono:      return .monospaced
        }
    }

    /// Aus Server-Wert (z.B. "default", "monospace") in iOS-Enum konvertieren.
    static func fromServerValue(_ value: String) -> ReaderFont {
        switch value {
        case "default":    return .system
        case "serif":      return .serif
        case "sans-serif": return .sansSerif
        case "monospace":  return .mono
        default:           return .system
        }
    }
}

enum ProgressEdge: String, CaseIterable {
    case left   = "left"
    case right  = "right"
    case top    = "top"
    case bottom = "bottom"
    case off    = "off"

    var label: String {
        switch self {
        case .left:   return "Links"
        case .right:  return "Rechts"
        case .top:    return "Oben"
        case .bottom: return "Unten"
        case .off:    return "Aus"
        }
    }

    var systemImage: String {
        switch self {
        case .left:   return "rectangle.lefthalf.inset.filled"
        case .right:  return "rectangle.righthalf.inset.filled"
        case .top:    return "rectangle.tophalf.inset.filled"
        case .bottom: return "rectangle.bottomhalf.inset.filled"
        case .off:    return "rectangle"
        }
    }
}

// MARK: – Store

/// Stores user preferences (not credentials) in UserDefaults.
final class PreferencesStore: @unchecked Sendable {
    static let shared = PreferencesStore()
    private init() {}

    private let defaults = UserDefaults.standard

    private enum Key {
        static let defaultFilter        = "merlin_default_filter"
        static let readerFontSize       = "merlin_reader_font_size"
        static let readerTheme          = "merlin_reader_theme"
        static let readerFont           = "merlin_reader_font"
        static let readerCustomFontFamily = "merlin_reader_custom_font_family"
        static let paperTexture         = "merlin_reader_paper_texture"
        static let handsFreeSpeed       = "merlin_reader_hands_free_speed"
        static let quoteMode            = "merlin_reader_quote_mode"
        static let quoteHintShown       = "merlin_reader_quote_hint_shown"
        static let quoteShowAuthor      = "merlin_reader_quote_show_author"
        static let quoteShowSource      = "merlin_reader_quote_show_source"
        static let quoteBackdrop        = "merlin_reader_quote_backdrop"
        static let quoteFont            = "merlin_reader_quote_font"
        static let quoteFontSize        = "merlin_reader_quote_font_size"
        static let quoteTextColor       = "merlin_reader_quote_text_color"
        static let quoteGlow            = "merlin_reader_quote_glow"
        static let quoteBlur            = "merlin_reader_quote_blur"
        static let progressEdge         = "merlin_progress_edge"
        static let lineHeight           = "merlin_line_height"
        static let saveProgress           = "merlin_save_progress"
        static let resumeOnOpen           = "merlin_resume_on_open"
        static let accentProgressColor    = "merlin_accent_progress_color"
        static let prefetchImagesWifiOnly = "merlin_prefetch_wifi_only"
        static let developerMode          = "merlin_developer_mode"
        static let excludedTagIds         = "merlin_excluded_tag_ids"
        static let hideArchivedInTagView  = "merlin_hide_archived_in_tag_view"
        static let cacheRetentionDays     = "merlin_cache_retention_days"
        static let offlineAudioDays       = "merlin_offline_audio_days"
        static let cachedCounts           = "merlin_cached_article_counts"
        static let cachedTags             = "merlin_cached_tags"
    }

    // MARK: – App preferences

    /// Tag-IDs, deren Artikel in der Artikelliste ausgeblendet werden.
    var excludedTagIds: Set<Int> {
        get {
            guard let data = defaults.data(forKey: Key.excludedTagIds),
                  let ids  = try? JSONDecoder().decode(Set<Int>.self, from: data) else { return [] }
            return ids
        }
        set {
            let data = try? JSONEncoder().encode(newValue)
            defaults.set(data, forKey: Key.excludedTagIds)
        }
    }

    /// „Archivierte ausblenden“ in der Tag-Ansicht (Zahnrad-Menü), gilt für
    /// alle Tags.
    var hideArchivedInTagView: Bool {
        get { defaults.bool(forKey: Key.hideArchivedInTagView) }
        set { defaults.set(newValue, forKey: Key.hideArchivedInTagView) }
    }

    // MARK: – Offline-Stand des Seitenmenüs

    /// Letzter bekannter Stand von Zählern und Tags fürs Seitenmenü, damit es
    /// auch offline (v.a. nach einem Kaltstart ohne Verbindung) nicht bei 0
    /// bzw. ohne Tags steht. Geschrieben von `ArticlesViewModel` bei jeder
    /// Änderung; `nil` = nichts gespeichert.
    var cachedCounts: ArticleCounts? {
        get { decoded(ArticleCounts.self, forKey: Key.cachedCounts) }
        set { encode(newValue, forKey: Key.cachedCounts) }
    }

    var cachedTags: [Tag]? {
        get { decoded([Tag].self, forKey: Key.cachedTags) }
        set { encode(newValue, forKey: Key.cachedTags) }
    }

    /// Beim Abmelden/„Cache leeren“: Zähler und Tags des alten Kontos nicht
    /// weiter anzeigen.
    func clearCachedListMeta() {
        defaults.removeObject(forKey: Key.cachedCounts)
        defaults.removeObject(forKey: Key.cachedTags)
    }

    private func decoded<T: Decodable>(_ type: T.Type, forKey key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func encode<T: Encodable>(_ value: T?, forKey key: String) {
        guard let value, let data = try? JSONEncoder().encode(value) else {
            defaults.removeObject(forKey: key)
            return
        }
        defaults.set(data, forKey: key)
    }

    var defaultFilter: ArticleFilter {
        get {
            guard let raw = defaults.string(forKey: Key.defaultFilter),
                  let filter = ArticleFilter(rawValue: raw) else { return .pagesUnread }
            return filter
        }
        set { defaults.set(newValue.rawValue, forKey: Key.defaultFilter) }
    }

    // MARK: – Reading positions
    //
    // Es wird ausschließlich die Fraktion (0–1) gespeichert/synchronisiert, nicht
    // mehr der absolute Pixel-Offset – siehe `saveScrollProgress`. Der alte
    // `merlin_pos_`-Schlüssel (Pixel) wird von `clearReadingPositions` weiterhin
    // mit aufgeräumt, falls noch Altbestände existieren.

    func clearReadingPositions() {
        let keys = defaults.dictionaryRepresentation().keys.filter {
            $0.hasPrefix("merlin_pos_") || $0.hasPrefix("merlin_pct_") || $0.hasPrefix("merlin_pcts_")
                || $0.hasPrefix("merlin_audio_pos_") || $0.hasPrefix("merlin_audio_ts_")
                || $0.hasPrefix("merlin_inline_media_")
        }
        keys.forEach { defaults.removeObject(forKey: $0) }
    }

    // MARK: – Reading progress (0–1, for card indicator + cross-device sync)
    //
    // Synchronisiert wird die Fraktion (0–1), nicht der Pixel-Offset (Pixel
    // variieren mit Erscheinungsbild/Gerät). Der Zeitstempel treibt die
    // geräteübergreifende Last-Write-Wins-Auflösung gegen den Server.

    func savedScrollProgress(for articleId: Int) -> CGFloat {
        CGFloat(defaults.double(forKey: "merlin_pct_\(articleId)"))
    }

    func saveScrollProgress(_ progress: CGFloat, for articleId: Int) {
        defaults.set(Double(progress), forKey: "merlin_pct_\(articleId)")
    }

    /// Epoch-Millis des letzten lokalen Progress-Writes (0 = noch nie auf diesem Gerät gespeichert).
    func savedScrollTimestamp(for articleId: Int) -> Int {
        defaults.integer(forKey: "merlin_pcts_\(articleId)")
    }

    func saveScrollTimestamp(_ timestampMillis: Int, for articleId: Int) {
        defaults.set(timestampMillis, forKey: "merlin_pcts_\(articleId)")
    }

    // MARK: – Media playback (position per article + global audio speed)
    //
    // Lokaler Stand für Audio und Video; Abgleich mit dem Server: `MediaPositionStore`.
    // Die Schlüssel heißen noch „audio“, damit gemerkte Positionen erhalten bleiben.

    /// Zuletzt gehörte/gesehene Position (Sekunden) eines Artikels; 0 = von vorn.
    func savedMediaPosition(for articleId: Int) -> Double {
        defaults.double(forKey: "merlin_audio_pos_\(articleId)")
    }

    /// Epoch-Millis des Stands (0 = nie bzw. von einer Version ohne Sync gespeichert).
    func savedMediaTimestamp(for articleId: Int) -> Int {
        defaults.integer(forKey: "merlin_audio_ts_\(articleId)")
    }

    func saveMediaPosition(_ seconds: Double, updatedAt: Int, for articleId: Int) {
        defaults.set(seconds, forKey: "merlin_audio_pos_\(articleId)")
        defaults.set(updatedAt, forKey: "merlin_audio_ts_\(articleId)")
    }

    /// Stände der Player mitten im Text eines Artikels, Schlüssel ist die Medien-URL.
    func savedInlineMediaPositions(for articleId: Int) -> [String: InlineMediaPosition] {
        guard let data = defaults.data(forKey: "merlin_inline_media_\(articleId)") else { return [:] }
        return (try? JSONDecoder().decode([String: InlineMediaPosition].self, from: data)) ?? [:]
    }

    func saveInlineMediaPosition(_ state: InlineMediaPosition, media: String, for articleId: Int) {
        var all = savedInlineMediaPositions(for: articleId)
        all[media] = state
        defaults.set(try? JSONEncoder().encode(all), forKey: "merlin_inline_media_\(articleId)")
    }

    /// Wiedergabegeschwindigkeit (0,75–2,0), gilt für alle Audio-Artikel.
    var audioRate: Float {
        get {
            let v = defaults.float(forKey: "merlin_audio_rate")
            return v == 0 ? 1.0 : v
        }
        set { defaults.set(newValue, forKey: "merlin_audio_rate") }
    }

    // MARK: – Reader preferences

    var readerFontSize: Int {
        get {
            let v = defaults.integer(forKey: Key.readerFontSize)
            return v == 0 ? 17 : v
        }
        set { defaults.set(newValue, forKey: Key.readerFontSize) }
    }

    var readerTheme: ReaderTheme {
        get {
            guard let raw = defaults.string(forKey: Key.readerTheme),
                  let theme = ReaderTheme(rawValue: raw) else { return .auto }
            return theme
        }
        set { defaults.set(newValue.rawValue, forKey: Key.readerTheme) }
    }

    /// Papierstruktur als Reader-Hintergrund (nur Hell/Sepia, siehe `PaperBackground`).
    /// Standard: an.
    var readerPaperTexture: Bool {
        get {
            guard defaults.object(forKey: Key.paperTexture) != nil else { return true }
            return defaults.bool(forKey: Key.paperTexture)
        }
        set { defaults.set(newValue, forKey: Key.paperTexture) }
    }

    /// Zuletzt gewählte Stellung des Geschwindigkeits-Sliders im Freihand-
    /// Lesemodus, 0…1 (siehe `AutoScrollController.speed(forSlider:)`).
    var readerHandsFreeSpeed: Double {
        get {
            guard defaults.object(forKey: Key.handsFreeSpeed) != nil else {
                return AutoScrollController.defaultSlider
            }
            return min(1, max(0, defaults.double(forKey: Key.handsFreeSpeed)))
        }
        set { defaults.set(newValue, forKey: Key.handsFreeSpeed) }
    }

    /// Zitat-Ansicht: bleibt eine Auswahl im Reader 5 s stehen, liegt der
    /// markierte Text allein auf Glas. Nur lokal (wie die Papierstruktur). Standard: an.
    var readerQuoteMode: Bool {
        get {
            guard defaults.object(forKey: Key.quoteMode) != nil else { return true }
            return defaults.bool(forKey: Key.quoteMode)
        }
        set { defaults.set(newValue, forKey: Key.quoteMode) }
    }

    /// Hinweis „Tippen zum Schließen“ wurde in der Zitat-Ansicht schon einmal gezeigt.
    var readerQuoteHintShown: Bool {
        get { defaults.bool(forKey: Key.quoteHintShown) }
        set { defaults.set(newValue, forKey: Key.quoteHintShown) }
    }

    /// Zitat-Ansicht: Zeile mit Autor bzw. Quelle unter dem Zitat (Standard: aus).
    var readerQuoteShowAuthor: Bool {
        get { defaults.bool(forKey: Key.quoteShowAuthor) }
        set { defaults.set(newValue, forKey: Key.quoteShowAuthor) }
    }
    var readerQuoteShowSource: Bool {
        get { defaults.bool(forKey: Key.quoteShowSource) }
        set { defaults.set(newValue, forKey: Key.quoteShowSource) }
    }

    /// Zitat-Ansicht: zuletzt gewählter Hintergrund hinter dem Glas
    /// (`QuoteBackdrop.rawValue`, 0 = der Artikel selbst).
    var readerQuoteBackdrop: Int {
        get { defaults.integer(forKey: Key.quoteBackdrop) }
        set { defaults.set(newValue, forKey: Key.quoteBackdrop) }
    }

    /// Zitat-Ansicht: Schrift (`QuoteFont.rawValue`, 0 = Original aus dem
    /// Artikel), Größe in pt (0 = wie im Reader) und Farbe (`QuoteTextColor`).
    var readerQuoteFont: Int {
        get { defaults.integer(forKey: Key.quoteFont) }
        set { defaults.set(newValue, forKey: Key.quoteFont) }
    }
    var readerQuoteFontSize: Double {
        get { defaults.double(forKey: Key.quoteFontSize) }
        set { defaults.set(newValue, forKey: Key.quoteFontSize) }
    }
    var readerQuoteTextColor: Int {
        get { defaults.integer(forKey: Key.quoteTextColor) }
        set { defaults.set(newValue, forKey: Key.quoteTextColor) }
    }
    /// Zitat-Ansicht: Schein hinter der Schrift (Standard: an).
    var readerQuoteGlow: Bool {
        get {
            guard defaults.object(forKey: Key.quoteGlow) != nil else { return true }
            return defaults.bool(forKey: Key.quoteGlow)
        }
        set { defaults.set(newValue, forKey: Key.quoteGlow) }
    }
    /// Zitat-Ansicht: Stärke des Weichzeichners im Glas, in pt (Standard 16).
    var readerQuoteBlur: Double {
        get {
            guard defaults.object(forKey: Key.quoteBlur) != nil else { return 16 }
            return defaults.double(forKey: Key.quoteBlur)
        }
        set { defaults.set(newValue, forKey: Key.quoteBlur) }
    }

    var readerFont: ReaderFont {
        get {
            guard let raw = defaults.string(forKey: Key.readerFont),
                  let font = ReaderFont(rawValue: raw) else { return .system }
            return font
        }
        set { defaults.set(newValue.rawValue, forKey: Key.readerFont) }
    }

    /// Installierte Schriftfamilie (`UIFont.familyNames`), die die Voreinstellung `readerFont` für
    /// Artikeltext und Plakat-Header überschreibt; `nil` = Voreinstellung nutzen.
    /// Bewusst nur lokal und NICHT mit dem Server gesynct: welche Schriften installiert sind, ist
    /// gerätespezifisch (Android kennt z. B. kein "Avenir Next"). Zum Server geht weiter nur die
    /// Voreinstellung, die zugleich als CSS-Fallback dient.
    var readerCustomFontFamily: String? {
        get {
            guard let name = defaults.string(forKey: Key.readerCustomFontFamily), !name.isEmpty else { return nil }
            return name
        }
        set {
            if let newValue, !newValue.isEmpty { defaults.set(newValue, forKey: Key.readerCustomFontFamily) }
            else { defaults.removeObject(forKey: Key.readerCustomFontFamily) }
        }
    }

    var progressEdge: ProgressEdge {
        get {
            guard let raw  = defaults.string(forKey: Key.progressEdge),
                  let edge = ProgressEdge(rawValue: raw) else { return .left }
            return edge
        }
        set { defaults.set(newValue.rawValue, forKey: Key.progressEdge) }
    }

    var lineHeight: Double {
        get {
            let v = defaults.double(forKey: Key.lineHeight)
            return v == 0 ? 1.6 : v
        }
        set { defaults.set(newValue, forKey: Key.lineHeight) }
    }

    /// When true, image prefetching only runs on Wi-Fi; cellular is skipped.
    /// Default: true (conservative – avoids unexpected data usage).
    var developerMode: Bool {
        get { defaults.bool(forKey: Key.developerMode) }
        set { defaults.set(newValue, forKey: Key.developerMode) }
    }

    var prefetchImagesOnWifiOnly: Bool {
        get {
            guard defaults.object(forKey: Key.prefetchImagesWifiOnly) != nil else { return true }
            return defaults.bool(forKey: Key.prefetchImagesWifiOnly)
        }
        set { defaults.set(newValue, forKey: Key.prefetchImagesWifiOnly) }
    }

    /// Anzahl Tage, die Artikel offline (im lokalen Cache) vorgehalten werden,
    /// bevor `ArticleCacheService` sie automatisch entfernt – gilt einheitlich
    /// für alle Artikel (auch Favoriten/Archiv), gezählt seit dem letzten
    /// lokalen Sync (Upsert), nicht seit der Erstellung auf dem Server.
    /// 0 = gar nicht offline vorhalten. Bewusst NICHT server-synchronisiert
    /// (wie `prefetchImagesOnWifiOnly`) – Speicherkapazität/-bedarf ist pro
    /// Gerät unterschiedlich (iPhone vs. iPad vs. Android-Tablet).
    var cacheRetentionDays: Int {
        get {
            guard defaults.object(forKey: Key.cacheRetentionDays) != nil else { return 30 }
            return defaults.integer(forKey: Key.cacheRetentionDays)
        }
        set { defaults.set(newValue, forKey: Key.cacheRetentionDays) }
    }

    /// Wie viele Tage heruntergeladenes Vorlese-Audio auf dem Gerät bleibt:
    /// 0 = bis zum Archivieren, nil = beim ersten Download noch zu fragen.
    var offlineAudioDays: Int? {
        get { defaults.object(forKey: Key.offlineAudioDays) as? Int }
        set { defaults.set(newValue, forKey: Key.offlineAudioDays) }
    }

    /// Uhrzeiten der Schnellauswahl für Erinnerungen.
    var reminderTimes: ReminderTimes {
        get { ReminderTimes(settings: defaults.dictionary(forKey: "merlin_reminder_times") as? [String: String] ?? [:]) }
        set { defaults.set(newValue.serverDict, forKey: "merlin_reminder_times") }
    }

    /// Ob der Server Erinnerungen abgleicht; steuert den Hinweis bei kurzfristigen Erinnerungen.
    var remindersSynced: Bool {
        get { defaults.bool(forKey: "merlin_reminders_synced") }
        set { defaults.set(newValue, forKey: "merlin_reminders_synced") }
    }

    var accentProgressColorHex: String {
        get {
            defaults.string(forKey: Key.accentProgressColor) ?? "#FF3B30"
        }
        set { defaults.set(newValue, forKey: Key.accentProgressColor) }
    }

    var saveProgress: Bool {
        get {
            guard defaults.object(forKey: Key.saveProgress) != nil else { return true }
            return defaults.bool(forKey: Key.saveProgress)
        }
        set { defaults.set(newValue, forKey: Key.saveProgress) }
    }

    var resumeOnOpen: Bool {
        get {
            guard defaults.object(forKey: Key.resumeOnOpen) != nil else { return true }
            return defaults.bool(forKey: Key.resumeOnOpen)
        }
        set { defaults.set(newValue, forKey: Key.resumeOnOpen) }
    }

    // MARK: – Server sync

    /// Wendet ein vom Server geladenes Settings-Dictionary an (server wins).
    /// Unbekannte Schlüssel werden ignoriert.
    func loadFromServer(_ settings: [String: String]) {
        if let v = settings["theme"],       let t = ReaderTheme(rawValue: v)    { readerTheme   = t }
        if let v = settings["fontFamily"]                                        { readerFont     = ReaderFont.fromServerValue(v) }
        if let v = settings["fontSize"],    let n = Int(v)                       { readerFontSize = n }
        if let v = settings["lineHeight"],  let d = Double(v)                    { lineHeight     = d }
        if let v = settings["progressEdge"], let e = ProgressEdge(rawValue: v)  { progressEdge   = e }
        if let v = settings["defaultView"]                                       { defaultFilter  = ArticleFilter.fromServerValue(v) }
        if let v = settings["saveProgress"]                                      { saveProgress          = v == "1" || v == "true" }
        if let v = settings["resumeOnOpen"]                                      { resumeOnOpen          = v == "1" || v == "true" }
        if let v = settings["accentColor"], !v.isEmpty                           { accentProgressColorHex = v }
        if settings["reminderEveningTime"] != nil                                { reminderTimes = ReminderTimes(settings: settings) }
    }

    /// Serialisiert alle sync-fähigen Einstellungen für den Server-PUT.
    func toServerDict() -> [String: Any] {
        [
            "theme":        readerTheme.rawValue,
            "fontFamily":   readerFont.serverValue,
            "fontSize":     readerFontSize,
            "lineHeight":   lineHeight,
            "progressEdge": progressEdge.rawValue,
            "defaultView":  defaultFilter.serverValue,
            "saveProgress": saveProgress ? "1" : "0",
            "resumeOnOpen": resumeOnOpen ? "1" : "0",
            "accentColor":  accentProgressColorHex,
        ].merging(reminderTimes.serverDict) { own, _ in own }
    }
}
