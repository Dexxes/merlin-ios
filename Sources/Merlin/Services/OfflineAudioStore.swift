import Foundation

// MARK: – OfflineAudioStore

/// Vorlese-Audio, das zum Offline-Hören auf dem Gerät liegt:
/// `Application Support/OfflineAudio/<articleId>.mp3`, ohne iCloud-Backup.
///
/// Wie lange eine Datei bleibt, wählt der Nutzer beim ersten Download
/// (`PreferencesStore.offlineAudioDays`, gilt je Gerät). Archivieren und
/// Löschen entfernen sie immer (`ArticleCacheService` meldet beides), für
/// Änderungen von anderen Geräten sorgt `reconcile()`.
@MainActor
final class OfflineAudioStore: ObservableObject {

    static let shared = OfflineAudioStore()

    @Published private(set) var stored: Set<Int> = []
    @Published private(set) var downloading: Set<Int> = []
    /// Fortschritt laufender Downloads in Prozent (geschätzt, höchstens 99).
    @Published private(set) var progress: [Int: Int] = [:]
    @Published var errorMessage: String? = nil

    private var tasks: [Int: Task<Void, Never>] = [:]

    private init() {
        purgeExpired()
    }

    // MARK: – Dateien

    private nonisolated static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("OfflineAudio", isDirectory: true)
    }

    private nonisolated static func file(_ articleId: Int) -> URL {
        directory.appendingPathComponent("\(articleId).mp3")
    }

    /// Die gespeicherte Datei, falls vorhanden und nicht abgelaufen.
    func localURL(for articleId: Int) -> URL? {
        purgeExpired()
        return stored.contains(articleId) ? Self.file(articleId) : nil
    }

    /// Entfernt abgelaufene Dateien und liest den Bestand neu ein.
    func purgeExpired(now: Date = Date()) {
        let days = PreferencesStore.shared.offlineAudioDays ?? 0
        let files = (try? FileManager.default.contentsOfDirectory(
            at: Self.directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        var kept: Set<Int> = []
        for url in files {
            guard let id = Int(url.deletingPathExtension().lastPathComponent) else { continue }
            let downloadedAt = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate ?? now
            // 0 = bis zum Archivieren.
            if days > 0, now.timeIntervalSince(downloadedAt) >= Double(days) * 86_400 {
                try? FileManager.default.removeItem(at: url)
            } else {
                kept.insert(id)
            }
        }
        if kept != stored { stored = kept }
    }

    func remove(_ articleId: Int) {
        tasks.removeValue(forKey: articleId)?.cancel()
        downloading.remove(articleId)
        progress[articleId] = nil
        try? FileManager.default.removeItem(at: Self.file(articleId))
        stored.remove(articleId)
    }

    /// Alles entfernen (Abmelden, Cache leeren): Artikel-IDs eines anderen
    /// Kontos dürfen nie auf diese Dateien treffen.
    func clear() {
        tasks.values.forEach { $0.cancel() }
        tasks = [:]
        downloading = []
        progress = [:]
        stored = []
        try? FileManager.default.removeItem(at: Self.directory)
    }

    /// Gleicht mit dem Server ab: Was anderswo archiviert oder gelöscht wurde,
    /// verschwindet auch hier. Ohne Netz bleibt alles liegen.
    func reconcile() async {
        purgeExpired()
        for id in stored {
            do {
                if try await MerlinAPI.shared.getArticle(id).isArchived { remove(id) }
            } catch MerlinAPIError.notFound {
                remove(id)
            } catch {
                // Offline o. ä.: später erneut.
            }
        }
    }

    // MARK: – Download

    func download(articleId: Int, lang: String) {
        guard tasks[articleId] == nil else { return }
        downloading.insert(articleId)
        errorMessage = nil
        tasks[articleId] = Task {
            do {
                try await fetch(articleId: articleId, lang: lang)
            } catch {
                if !Task.isCancelled {
                    errorMessage = String(format: L("tts.offline.failed"), error.localizedDescription)
                }
            }
            if !Task.isCancelled {
                tasks[articleId] = nil
                downloading.remove(articleId)
                progress[articleId] = nil
            }
        }
    }

    private enum DownloadError: LocalizedError {
        case unsupported, server(Int)

        var errorDescription: String? {
            switch self {
            case .unsupported:      return L("tts.offline.unsupported")
            case .server(let code): return String(format: L("tts.error.server"), code)
            }
        }
    }

    /// Am Ende jedes vollständigen Downloads (TtsStreamService::END_MARKER):
    /// Die Länge steht beim Streamen noch nicht fest.
    private nonisolated static let endMarker = Data("MERLIN-AUDIO-END".utf8)

    /// `download=1` rendert den ganzen Artikel und streamt ihn; der Server
    /// behält nichts.
    private func fetch(articleId: Int, lang: String) async throws {
        let base = try MerlinAPI.shared.ttsStreamURL(articleId: articleId, lang: lang)
        guard var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else {
            throw DownloadError.unsupported
        }
        components.queryItems?.append(URLQueryItem(name: "download", value: "1"))
        guard let url = components.url else { throw DownloadError.unsupported }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 120)
        request.setValue(CredentialsStore.shared.basicAuthHeader ?? "", forHTTPHeaderField: "Authorization")

        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("tts-\(UUID().uuidString).mp3")
        defer { try? FileManager.default.removeItem(at: temp) }
        try await Self.receive(request, into: temp) { [weak self] percent in
            guard let self, self.downloading.contains(articleId) else { return }
            self.progress[articleId] = percent
        }
        try Self.stripEndMarker(temp)
        try Task.checkCancellation()
        try save(temp, articleId: articleId)
    }

    /// MP3 mit 48 kbit/s (Vorgabe von merlin-tts).
    private nonisolated static let bytesPerSecond = 6000.0

    /// Schreibt die Antwort nach `file` und meldet den Fortschritt. Die Größe
    /// steht beim Streamen noch nicht fest: aus der geschätzten Dauer.
    private nonisolated static func receive(
        _ request: URLRequest,
        into file: URL,
        onProgress: @escaping @MainActor @Sendable (Int) -> Void
    ) async throws {
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw DownloadError.unsupported }
        guard http.statusCode == 200 else { throw DownloadError.server(http.statusCode) }
        // Ein alter Server streamt ohne Marke.
        guard http.value(forHTTPHeaderField: "X-Merlin-Audio-Marker") == "1" else {
            bytes.task.cancel()
            throw DownloadError.unsupported
        }
        let expected = (http.value(forHTTPHeaderField: "X-Merlin-Audio-Duration").flatMap(Double.init) ?? 0)
            * bytesPerSecond

        guard FileManager.default.createFile(atPath: file.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }

        var buffer = Data()
        var received = 0
        var shown = -1
        for try await byte in bytes {
            buffer.append(byte)
            if buffer.count < 8192 { continue }
            try handle.write(contentsOf: buffer)
            received += buffer.count
            buffer.removeAll(keepingCapacity: true)
            guard expected > 0 else { continue }
            let percent = min(99, Int(Double(received) * 100 / expected))
            if percent != shown {
                shown = percent
                await onProgress(percent)
            }
        }
        try handle.write(contentsOf: buffer)
    }

    /// Prüft die Schlussmarke und schneidet sie ab; fehlt sie, kam nicht alles an.
    private nonisolated static func stripEndMarker(_ file: URL) throws {
        let handle = try FileHandle(forUpdating: file)
        defer { try? handle.close() }
        let size = try handle.seekToEnd()
        let length = UInt64(endMarker.count)
        guard size > length else { throw URLError(.networkConnectionLost) }
        try handle.seek(toOffset: size - length)
        guard try handle.readToEnd() == endMarker else { throw URLError(.networkConnectionLost) }
        try handle.truncate(atOffset: size - length)
    }

    private func save(_ temp: URL, articleId: Int) throws {
        var directory = Self.directory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? directory.setResourceValues(values)

        let target = Self.file(articleId)
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.moveItem(at: temp, to: target)
        // Die Aufbewahrungsdauer zählt ab dem Download.
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: target.path)
        stored.insert(articleId)
    }
}
