import Foundation

/// Domains, die Merlin nicht abrufen kann (`GET /api/unsupported-sites`,
/// content-filters/$unsupported.xml in merlin-nextcloud). Für sie geht gar
/// keine Hinzufügen-Anfrage raus.
public enum UnsupportedSites {
    private struct Response: Decodable { let domains: [String] }

    /// Domain von `url`, wenn die Server-Antwort `listResponse` sie nennt, sonst nil.
    /// Abgleich wie auf dem Server: ohne "www.", exakt oder über einen
    /// Wildcard-Eintrag "_.<eltern-domain>".
    public static func match(_ url: String, listResponse: Data) -> String? {
        guard let list = try? JSONDecoder().decode(Response.self, from: listResponse),
              var host = URL(string: url)?.host?.lowercased() else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        let labels = host.split(separator: ".")
        var candidates = [host]
        if labels.count > 2 {
            for i in 1..<(labels.count - 1) {
                candidates.append("_." + labels[i...].joined(separator: "."))
            }
        }
        return candidates.contains(where: list.domains.contains) ? host : nil
    }
}
