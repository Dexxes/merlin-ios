import Foundation

/// Meldungen zu fehlerhaft dargestellten Artikeln. Sie gehen an den eigenen
/// Merlin-Server, der sie speichert oder als GitHub-Issue anlegt. Meldungen
/// sind anonym.
actor ReportService {

    static let shared = ReportService()
    private init() {}

    /// Meldet einen Artikel mit optionalem Kommentar.
    func report(url: String, comment: String = "") async throws {
        do {
            try await MerlinAPI.shared.reportArticle(url: url, comment: comment)
        } catch MerlinAPIError.serverError {
            throw ReportError.serverError
        }
    }

    /// Ob Meldungen öffentlich auf GitHub stehen (Hinweis im Melde-Sheet).
    /// Lässt sich das nicht klären, zeigt das Sheet den Hinweis vorsichtshalber.
    func isPublic() async -> Bool {
        guard let settings = try? await MerlinAPI.shared.getSettings() else { return true }
        // Bool kommt über SettingValue als "1"/"0"; ältere Server senden nichts.
        return settings["reportsPublic"] == "1"
    }

    enum ReportError: LocalizedError {
        case serverError

        var errorDescription: String? {
            L("report.error.serverRejected")
        }
    }
}
