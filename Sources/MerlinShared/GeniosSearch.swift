import Foundation

/// Eine Bibliothek mit GENIOS eBib (`GET /api/genios-libraries`).
public struct GeniosLibrary: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let host: String

    public init(id: String, name: String, host: String) {
        self.id = id
        self.name = name
        self.host = host
    }
}

/// Link „Bei Genios suchen“: öffnet die Suche der GENIOS eBib einer Bibliothek,
/// für die der Nutzer einen Ausweis hat, im Browser. Die Anmeldung macht der Nutzer selbst,
/// Merlin kennt die Bibliotheks-Zugangsdaten nicht und ruft nichts ab.
/// Gegenstück in merlin-nextcloud: frontend/src/genios.js.
public enum GeniosSearch {
    /// Websites mit Bezahlschranke der Titel, die die VÖBB über Genios anbietet
    /// (https://www.voebb.de/online-zeitschriften, Stand Dezember 2026). Subdomains zählen mit.
    /// Frei lesbare Seiten (taz.de, focus.de, bunte.de, rollingstone.de,
    /// boerse-online.de, brandeins.de) fehlen absichtlich.
    static let domains = [
        "abendblatt.de", "augsburger-allgemeine.de", "berliner-kurier.de", "berliner-zeitung.de",
        "bz-berlin.de", "cicero.de", "faz.net",
        "handelsblatt.com", "heise.de", "ksta.de", "maz-online.de",
        "monde-diplomatique.de", "morgenpost.de", "noz.de", "nzz.ch", "pnp.de",
        "rp-online.de", "spiegel.de", "stern.de", "sueddeutsche.de", "tagesspiegel.de",
        "thueringer-allgemeine.de", "waz.de", "welt.de", "wiwo.de", "zeit.de",
    ]

    /// Online- und Druckausgabe erscheinen oft an verschiedenen Tagen.
    private static let daysAround = 7

    /// Keine Personen: solche Autorenangaben taugen nicht als Suchbegriff.
    private static let notAPerson: Set<String> = [
        "redaktion", "redaktionsnetzwerk", "dpa", "afp", "reuters", "kna", "epd", "sid", "ap",
        "online", "newsroom", "team", "agenturen",
    ]

    private static let stopwords: Set<String> = [
        "aber", "alle", "allen", "alles", "auch", "dabei", "damit", "dann", "dass", "dein", "deine",
        "denn", "dieser", "diese", "diesem", "diesen", "dieses", "doch", "durch", "einem", "einen",
        "einer", "eines", "etwas", "gegen", "haben", "heute", "ihre", "ihren", "immer", "jetzt",
        "kann", "kommt", "können", "mehr", "muss", "müssen", "nach", "nicht", "noch", "ohne",
        "schon", "sein", "seine", "seinen", "sich", "sind", "soll", "sollen", "über", "unter",
        "viele", "warum", "weil", "wenn", "werden", "wieder", "will", "wird", "wollen", "zwischen",
    ]

    /// IDs aus der Einstellung `geniosLibraries` (JSON-Array als String).
    public static func selectedIDs(_ setting: String) -> [String] {
        (try? JSONDecoder().decode([String].self, from: Data(setting.utf8))) ?? []
    }

    /// Such-Link für einen Artikel, oder `nil`: Website nicht bei Genios, eigene
    /// Zugangsdaten für sie vorhanden, oder nichts zum Suchen.
    /// - Parameters:
    ///   - authors: Namen in der Reihenfolge des Artikels.
    ///   - publishedAt: ISO-8601-Zeitpunkt, nur der Kalendertag zählt.
    ///   - loginDomains: Domains mit funktionierendem eigenem Login.
    ///   - libraryHost: Genios-Adresse der Bibliothek, z. B. `bib-voebb.genios.de`.
    public static func url(
        articleURL: String,
        title: String,
        authors: [String],
        siteName: String?,
        publishedAt: String?,
        loginDomains: [String],
        libraryHost: String
    ) -> URL? {
        // Nur an GENIOS-Adressen verlinken, egal was die Liste vom Server enthält.
        guard libraryHost.range(of: #"^[a-z0-9-]+\.genios\.de$"#, options: .regularExpression) != nil,
              let components = URLComponents(string: articleURL),
              let scheme = components.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = components.host?.lowercased(),
              domains.contains(where: { isWithin(host, $0) }),
              !loginDomains.contains(where: { isWithin(host, $0) })
        else { return nil }

        let query: String
        if let author = authorName(authors, siteName: siteName) {
            query = "\"\(author)\""
        } else {
            query = titleWords(title).joined(separator: " ")
        }
        guard !query.isEmpty else { return nil }

        var unreserved = CharacterSet()
        unreserved.insert(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: unreserved) else { return nil }

        var result = "https://\(libraryHost)/searchResult/Alle?requestText=\(encoded)"
        if let publishedAt, let from = day(publishedAt, offset: -daysAround), let to = day(publishedAt, offset: daysAround) {
            result += "&date=from_\(from)&date=to_\(to)"
        }
        return URL(string: result)
    }

    private static func isWithin(_ host: String, _ domain: String) -> Bool {
        let base = domain.hasPrefix("_.") ? String(domain.dropFirst(2)) : domain
        return host == base || host.hasSuffix(".\(base)")
    }

    private static func authorName(_ authors: [String], siteName: String?) -> String? {
        let site = (siteName ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for raw in authors {
            var name = raw.replacingOccurrences(of: #"^\s*([Vv]on|[Bb]y)\s+"#, with: "", options: .regularExpression)
            if let separator = name.range(of: #",|;|&|/|\||\s+und\s+|\s+and\s+"#, options: .regularExpression) {
                name = String(name[..<separator.lowerBound])
            }
            name.removeAll { "\"()".contains($0) }
            let parts = name.split(whereSeparator: \.isWhitespace).map(String.init)
            name = parts.joined(separator: " ")
            // Ein einzelnes Wort ist meist ein Kürzel und trifft zu viel.
            guard parts.count > 1, !name.contains(where: \.isNumber) else { continue }
            if name.lowercased().split(whereSeparator: { !$0.isLetter }).contains(where: { notAPerson.contains(String($0)) }) {
                continue
            }
            if !site.isEmpty, name.lowercased().contains(site) { continue }
            return name
        }
        return nil
    }

    /// Die drei längsten aussagekräftigen Wörter der Überschrift, in Lesereihenfolge.
    private static func titleWords(_ title: String) -> [String] {
        // „Überschrift - DER SPIEGEL“: den Namen der Seite nicht mitsuchen.
        let headline = title.replacingOccurrences(of: #"\s+[-–—|]\s+[^-–—|]*$"#, with: "", options: .regularExpression)
        let words = headline
            .split(whereSeparator: { !($0.isLetter || $0.isNumber || $0 == "-") })
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "-")) }
        return words.enumerated()
            .filter { $0.element.count >= 4 && !stopwords.contains($0.element.lowercased()) }
            .sorted { ($1.element.count, $0.offset) < ($0.element.count, $1.offset) }
            .prefix(3)
            .sorted { $0.offset < $1.offset }
            .map(\.element)
    }

    /// „TT.MM.JJJJ“, um `offset` Tage gegenüber dem Kalendertag der Angabe verschoben.
    private static func day(_ iso: String, offset: Int) -> String? {
        let numbers = iso.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard numbers.count == 3 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let components = DateComponents(year: numbers[0], month: numbers[1], day: numbers[2])
        guard let date = calendar.date(from: components),
              let shifted = calendar.date(byAdding: .day, value: offset, to: date) else { return nil }
        let result = calendar.dateComponents([.year, .month, .day], from: shifted)
        return String(format: "%02d.%02d.%04d", result.day ?? 0, result.month ?? 0, result.year ?? 0)
    }
}
