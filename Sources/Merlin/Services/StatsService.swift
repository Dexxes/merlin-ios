import CoreLocation
import Foundation
import MerlinShared

/// `read` (Lesesitzung) oder `locate` (Standort zu `save`/`archive` nachreichen).
struct StatsEvent: Codable, Sendable {
    let type: String
    let articleId: Int
    let context: StatsContext
    var eventType: String? = nil
    var duration: Int? = nil
    var progress: Double? = nil
    /// Gegen doppeltes Senden.
    var key: String? = nil
}

/// Meldet Lesesitzungen und Standorte an die Lesestatistik des Servers. Speichern und Archivieren
/// erfasst der Server selbst. Nicht zustellbare Meldungen warten auf den nächsten Versuch.
@MainActor
final class StatsService {
    static let shared = StatsService()
    private let queueKey = "merlin_stats_pending_v1"
    private let passive = StatsLocator()

    /// Kontext mit dem zuletzt bekannten Standort, ohne zu warten (für die Offline-Queue).
    func context() -> StatsContext { StatsContext().with(passive.lastKnown) }

    /// Beginnt eine Messung; liefert `nil`, wenn Orte aus sind.
    func measure() -> Task<CLLocation?, Never> {
        Task { await StatsLocator().current() }
    }

    /// Standort zu einem gerade gespeicherten oder archivierten Artikel nachreichen.
    func reportLocation(articleId: Int, eventType: String) {
        guard StatsLocator.isEnabled else { return }
        let measured = measure()
        Task {
            guard let location = await measured.value else { return }
            await send(StatsEvent(type: "locate", articleId: articleId,
                                  context: StatsContext().with(location), eventType: eventType))
        }
    }

    func reportReading(articleId: Int, startedAt: Date, seconds: Int, progress: Double,
                       location: Task<CLLocation?, Never>) {
        guard seconds >= 3 else { location.cancel(); return }
        Task {
            // Nach dem Abbruch liefert die Messung sofort den bisher besten Wert.
            let limit = Task { try? await Task.sleep(for: .seconds(5)); location.cancel() }
            let measured = await location.value
            limit.cancel()
            var context = StatsContext(date: startedAt)
            context = context.with(measured)
            await send(StatsEvent(type: "read", articleId: articleId, context: context, duration: seconds,
                                  progress: min(max(progress, 0), 1),
                                  key: "ios-\(articleId)-\(context.occurredAt)"))
        }
    }

    private var waiting: [StatsEvent] {
        get {
            guard let data = UserDefaults.standard.data(forKey: queueKey) else { return [] }
            return (try? JSONDecoder().decode([StatsEvent].self, from: data)) ?? []
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: queueKey) }
    }

    private func send(_ event: StatsEvent) async {
        // Erst merken, dann senden: geht die App dabei in den Hintergrund, bleibt die Meldung.
        waiting = Array((waiting + [event]).suffix(500))
        await flush()
    }

    private var isFlushing = false

    func flush() async {
        guard !isFlushing else { return }
        isFlushing = true
        defer { isFlushing = false }
        while !waiting.isEmpty {
            let batch = Array(waiting.prefix(100))
            do {
                try await MerlinAPI.shared.postStatsEvents(batch)
            } catch MerlinAPIError.networkError {
                return
            } catch {
                // Server ohne Statistik oder abgelehnt: nicht ewig wiederholen.
            }
            waiting = Array(waiting.dropFirst(batch.count))
        }
    }
}

/// Lesezeit eines geöffneten Artikels: zählt, solange die App sichtbar ist und sich in den letzten
/// drei Minuten der Lesefortschritt bewegt hat, oder solange vorgelesen bzw. selbst gescrollt wird.
@MainActor
final class ReadingSession {
    var progress = 0.0 { didSet { if progress != oldValue { lastActivity = Date() } } }
    var playing = false
    var visible = true { didSet { if visible { lastActivity = Date() } } }

    private var articleId = 0
    private var lastActivity = Date()
    private var startedAt = Date()
    private var seconds = 0
    private var location: Task<CLLocation?, Never>?

    func run(articleId: Int) async {
        self.articleId = articleId
        lastActivity = Date()
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            if playing || (visible && Date().timeIntervalSince(lastActivity) < 180) {
                if seconds == 0 {
                    startedAt = Date()
                    location = StatsService.shared.measure()
                }
                seconds += 1
            }
        }
    }

    func flush() {
        if let location {
            StatsService.shared.reportReading(articleId: articleId, startedAt: startedAt,
                                              seconds: seconds, progress: progress, location: location)
        }
        seconds = 0
        location = nil
    }
}
