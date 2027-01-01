import Foundation

/// Gerät, Zeitpunkt und – nur wenn Orte eingeschaltet sind – Standort einer Aktion für die
/// Lesestatistik (merlin-server, `/api/stats`).
public struct StatsContext: Codable, Sendable, Equatable {
    public var client: String
    /// Minuten östlich von UTC.
    public var tzOffset: Int
    /// Unix-Sekunden, auch für nachgeholte Offline-Aktionen.
    public var occurredAt: Int
    public var lat: Double?
    public var lon: Double?
    /// Meter.
    public var accuracy: Double?

    public init(date: Date = Date()) {
        client = "ios"
        tzOffset = TimeZone.current.secondsFromGMT(for: date) / 60
        occurredAt = Int(date.timeIntervalSince1970)
    }

    /// Für Anfragen, die ihren Body mit `JSONSerialization` bauen.
    public var jsonObject: [String: Any] {
        var object: [String: Any] = ["client": client, "tzOffset": tzOffset, "occurredAt": occurredAt]
        if let lat, let lon {
            object["lat"] = lat
            object["lon"] = lon
        }
        if let accuracy { object["accuracy"] = accuracy }
        return object
    }
}
