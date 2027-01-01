import Foundation

/// Findet heraus, ob hinter einer Adresse die Nextcloud-App oder merlin-server
/// (Standalone) läuft, wie `ServerDetection` unter Android und `detectBackend()`
/// in den Browser-Erweiterungen: nur über das anmeldefreie `/api/capabilities`.
public enum ServerDetection {
    public enum Kind: String, Sendable {
        case nextcloud
        case standalone
    }

    static let nextcloudPath = "/index.php/apps/merlin/api/capabilities"
    static let standalonePath = "/api/capabilities"

    /// `fetch` liefert den Antworttext zu einer Adresse, `nil` bei einem
    /// HTTP-Fehler, und wirft, wenn der Server nicht erreichbar ist.
    /// Ergebnis `nil` = kein Merlin-Server.
    public static func detect(baseURL: String,
                              fetch: @Sendable (String) async throws -> Data?) async rethrows -> Kind? {
        if backend(of: try await fetch(baseURL + nextcloudPath)) == Kind.nextcloud.rawValue {
            return .nextcloud
        }
        if backend(of: try await fetch(baseURL + standalonePath)) == Kind.standalone.rawValue {
            return .standalone
        }
        return nil
    }

    private static func backend(of data: Data?) -> String? {
        guard let data,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return object["backend"] as? String
    }
}
