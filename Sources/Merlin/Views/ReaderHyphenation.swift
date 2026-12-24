import Foundation
import NaturalLanguage

/// Silbentrennung im Reader. WebKit trennt nur richtig, wenn das `lang` des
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
}
