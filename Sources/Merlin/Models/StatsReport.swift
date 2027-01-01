import Foundation

/// Antwort von `GET /api/stats` (merlin-server, `core/src/Api/StatsApi.php`).
struct StatsReport: Decodable, Sendable {
    let enabled: Bool
    let totals: Totals
    let sites: [Site]
    let tags: [Count]
    let authors: [Count]
    let clients: [Count]
    let heatmap: Heatmap
    let timeline: Timeline
    let pile: Pile
    let lag: Lag
    let dropoff: [DropOff]
    let places: Places

    struct Totals: Decodable, Sendable {
        let saved, opened, finished, archived, readSeconds: Int
    }

    struct Site: Decodable, Sendable, Identifiable {
        var id: String { domain }
        let domain: String
        let saved, opened, finished, unread, seconds, paywalled, highlights, comments: Int
    }

    struct Count: Decodable, Sendable, Identifiable {
        var id: String { name }
        let name: String
        let count: Int
    }

    /// Je 7 Zeilen (0 = Montag) zu 24 Stunden.
    struct Heatmap: Decodable, Sendable {
        let save, read, archive: [[Int]]
    }

    struct Timeline: Decodable, Sendable {
        let points: [Point]
    }

    struct Point: Decodable, Sendable, Identifiable {
        var id: String { date }
        let date: String
        let saved, open: Int
    }

    struct Pile: Decodable, Sendable {
        let open, oldestDays, openMinutes: Int
    }

    struct Lag: Decodable, Sendable {
        let saveToReadDays, saveToArchiveDays, publishToSaveDays: Double?
    }

    struct DropOff: Decodable, Sendable, Identifiable {
        var id: String { length }
        let length: String
        let count: Int
        let progress: Double
    }

    struct Places: Decodable, Sendable {
        let hasLocations: Bool
        let list: [Spot]
        let named: [NamedPlace]
    }

    /// Eigener Ort oder Häufung von Standorten.
    struct Spot: Decodable, Sendable {
        let placeId: Int?
        let name: String?
        let lat, lon: Double
        let save, read, archive: Int
        let sites: [Count]
    }

    struct NamedPlace: Decodable, Sendable, Identifiable {
        let id: Int
        let name: String
        let lat, lon: Double
        let radius: Int
    }
}
