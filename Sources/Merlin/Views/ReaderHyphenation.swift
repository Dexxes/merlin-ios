import Foundation
import NaturalLanguage

/// Silbentrennung im Reader sowie in Titeln und Teasern. WebKit trennt nur richtig, wenn das `lang` des
/// Dokuments zur Sprache des Textes passt; deshalb wird sie aus dem Artikeltext
/// erkannt. Die Trennstriche entstehen erst beim Umbruch, der Text im DOM bleibt
/// unverändert (Markierungen, Suche und Vorlesen merken davon nichts).
@MainActor
enum ReaderHyphenation {

    /// Nur Fließtext: Überschriften, Zitate, Code und Tabellen bleiben ungetrennt.
    static let css = """
        p, li, dd, figcaption {
          -webkit-hyphens: auto;
          hyphens: auto;
          -webkit-hyphenate-limit-before: 3;
          -webkit-hyphenate-limit-after: 3;
          -webkit-hyphenate-limit-lines: 2;
        }
        blockquote, blockquote *, table *, pre, code {
          -webkit-hyphens: manual;
          hyphens: manual;
        }
        """

    /// Leerer Eintrag = „nicht erkannt“. Das HTML wird bei jedem Neuzeichnen
    /// des Readers gebaut, die Erkennung soll nur einmal je Artikel laufen.
    private static let cache = NSCache<NSString, NSString>()

    /// Sprachcode (z. B. `de`, `en`) des Artikels oder nil, wenn er sich nicht
    /// sicher bestimmen lässt – dann wird nicht getrennt.
    static func language(ofHTML html: String) -> String? {
        let key = html as NSString
        if let cached = cache.object(forKey: key) {
            return cached.length == 0 ? nil : cached as String
        }
        // Der Anfang genügt; Markup und Entities zählen nicht zum Text.
        let text = String(html.prefix(20_000))
            .replacingOccurrences(of: "<[^>]*>|&#?[a-zA-Z0-9]+;", with: " ", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(text.prefix(2_000)))
        let best = recognizer.languageHypotheses(withMaximum: 1).first
        let language = best.flatMap { $0.value >= 0.65 ? $0.key.rawValue : nil }
        cache.setObject((language ?? "") as NSString, forKey: key)
        return language
    }

    // MARK: - Titel und Teaser (SwiftUI)

    /// SwiftUIs `Text` trennt von sich aus nicht, bricht aber an weichen
    /// Trennzeichen (U+00AD) um. `context` ist der Text, aus dem die Sprache
    /// erkannt wird (Titel plus Teaser, ein Titel allein ist oft zu kurz).
    /// Bei unsicherer Sprache bleibt der Text unverändert.
    static func softHyphenated(_ text: String, context: String) -> String {
        // Ohne Titel steht hier die URL, die ungetrennt bleibt.
        guard !text.contains("://"), let language = language(ofHTML: context) else { return text }
        let locale = Locale(identifier: language) as CFLocale
        guard CFStringIsHyphenationAvailableForLocale(locale) else { return text }

        let result = NSMutableString(string: text)
        var words: [NSRange] = []
        result.enumerateSubstrings(in: NSRange(location: 0, length: result.length),
                                   options: .byWords) { _, range, _, _ in words.append(range) }
        // Von hinten, damit die Bereiche davor beim Einfügen gültig bleiben.
        for word in words.reversed() where word.length >= 6 {
            let range = CFRange(location: word.location, length: word.length)
            // Eingefügt wird immer links der vorigen Stelle, `range` bleibt gültig.
            var index = word.location + word.length - 2
            while true {
                let position = CFStringGetHyphenationLocationBeforeIndex(
                    result as CFString, index, range, 0, locale, nil)
                // Mindestens drei Zeichen vor und nach dem Trennstrich.
                guard position != kCFNotFound, position - word.location >= 3 else { break }
                if word.location + word.length - position >= 3 {
                    result.insert("\u{00AD}", at: position)
                }
                index = position
            }
        }
        return result as String
    }
}
