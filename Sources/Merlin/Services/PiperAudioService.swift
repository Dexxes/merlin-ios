import Foundation
import AVFoundation
import NaturalLanguage

/// Startstelle für „Ab hier vorlesen“: Artikeltext ab dort und ungefähre Lage (0 bis 1).
struct ReadAloudSpot: Decodable, Sendable {
    let from: String
    let pos: Double
}

// MARK: – PiperAudioService

/// Lädt TTS-Audio vom Merlin-Server per Streaming und spielt es progressiv ab.
///
/// Warum URLSession.bytes + AVPlayer statt URLSession.data + AVAudioPlayer?
///   URLSession.data puffert die gesamte Antwort im RAM bevor es zurückkehrt.
///   Bei einem langen Artikel (3+ Minuten Audio) = 3+ Minuten Wartezeit.
///
///   URLSession.bytes liefert einen AsyncSequence von Bytes. Wir schreiben
///   jeden 64-KB-Block sofort in eine Temp-Datei. Sobald 24 KB (≈ 4 Sekunden
///   Audio bei 48 kbps) angekommen sind, starten wir AVPlayer auf der lokalen
///   Datei. AVPlayer liest die Datei sequenziell und spielt ab, während der
///   Download im Hintergrund weiterläuft.
///
///   AVPlayer liest die Länge der Datei beim Öffnen ein und hört am damaligen
///   Ende auf, auch wenn die Datei inzwischen gewachsen oder der Download längst
///   fertig ist. Deshalb merkt sich der Service, mit wie vielen Bytes das
///   aktuelle AVPlayerItem geöffnet wurde, und öffnet die Datei an dieser Stelle
///   neu, solange seitdem Bytes dazugekommen sind.
///
/// Ablauf:
///   start() → URLSession.bytes(for:) → 8-KB-Blöcke in Temp-Datei →
///   nach 24 KB: AVPlayer(url: tempFile).play() →
///   AVPlayerItemDidPlayToEndTime → handleItemEnd(): nachladen, auf Daten
///   warten oder beenden
@MainActor
final class PiperAudioService: NSObject, ObservableObject {

    // MARK: – Published state

    @Published var isLoading:        Bool    = false   // Wahr während Download vor Wiedergabestart
    @Published var isPlaying:        Bool    = false
    @Published var isPaused:         Bool    = false
    @Published var hasContent:       Bool    = false   // Steuert TTS-Panel-Sichtbarkeit
    @Published var currentArticleId: Int?   = nil     // Artikel der gerade abgespielt wird
    @Published var elapsed:          Double  = 0.0     // Millisekunden seit Wiedergabestart
    @Published var totalDuration:    Double? = nil     // Millisekunden
    @Published var errorMessage:     String? = nil
    @Published var downloadProgress: Double  = 0.0     // 0..1 Ladefortschritt
    @Published var loadingStep:      String  = ""      // Aktueller Schritt beim Laden

    var progress: Double {
        guard let total = totalDuration, total > 0 else { return 0 }
        return min(elapsed / total, 1.0)
    }

    // MARK: – Private

    /// Sprache der laufenden Wiedergabe, für den Download derselben Fassung.
    private(set) var currentLang = "de"

    private var player:              AVPlayer?
    private var playerItem:          AVPlayerItem?
    private var timeObserver:        Any?
    private var endObserver:         Any?
    private var sessionObservers:    [NSObjectProtocol] = []
    private var stallTimer:          Timer?
    private var tempFileURL:         URL?
    private var downloadWorkTask:    Task<Void, Never>?
    private var downloadIsDone:      Bool = false
    private var isRefreshing:        Bool = false
    /// Bisher in die Temp-Datei geschriebene Bytes.
    private var receivedBytes:       Int64 = 0
    /// Stand von receivedBytes, als das aktuelle AVPlayerItem geöffnet wurde.
    private var itemBytes:           Int64 = 0
    /// Das aktuelle Item ist am Ende, es fehlen aber noch Daten zum Nachladen.
    private var isWaitingForData:    Bool = false
    /// Aufeinanderfolgende Timer-Takte, in denen der Player ungewollt stand.
    private var pausedTicks:         Int = 0
    /// Mindestzuwachs (≈ 4 s Audio), bevor während des Downloads neu geöffnet wird.
    private let reloadThreshold:     Int64 = 32_768

    /// 24 KB ≈ 3–4 Sekunden Puffer vor Abspielbeginn (3 s bei 64 kbps, 4 s bei 48 kbps).
    /// Der Server synthetisiert deutlich schneller als Echtzeit, der Download ist
    /// deshalb schnell voraus. Ein größerer Puffer verzögert nur den ersten Ton.
    private let playbackThreshold: Int64 = 24_000

    // MARK: – Public API

    func start(articleId: Int, lang: String, estimatedSeconds: Double? = nil, from spot: ReadAloudSpot? = nil) {
        stopInternal()
        hasContent       = true
        currentArticleId = articleId
        isLoading        = true
        errorMessage     = nil
        elapsed          = 0
        downloadProgress = 0
        totalDuration    = estimatedSeconds.map { $0 * 1000 }
        downloadIsDone   = false
        currentLang      = lang
        loadingStep      = L("tts.step.preparingText")

        // Heruntergeladenes Audio spielt ohne Netz. „Ab hier vorlesen“ kommt
        // immer vom Server, die Datei enthält den ganzen Artikel.
        if spot == nil, let file = OfflineAudioStore.shared.localURL(for: articleId) {
            playStored(file)
            return
        }

        // Auth-Header hier auf dem MainActor lesen, bevor der detached Task startet.
        let authHeader = CredentialsStore.shared.basicAuthHeader ?? ""

        // Task.detached: Download-Loop läuft auf dem cooperative Thread Pool,
        // nicht auf dem MainActor. UI-Updates in doStart() erfolgen explizit
        // per await MainActor.run { }.
        downloadWorkTask = Task.detached { [weak self] in
            await self?.doStart(articleId: articleId, lang: lang, spot: spot, authHeader: authHeader)
        }
    }

    func togglePlayPause() {
        if isPlaying { pause() } else if isPaused { resume() }
    }

    func pause() {
        guard isPlaying else { return }
        player?.pause()
        stallTimer?.invalidate()
        stallTimer = nil
        isPlaying = false
        isPaused  = true
    }

    func resume() {
        guard isPaused else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        player?.play()
        isPlaying = true
        isPaused  = false
        startStallTimer()
    }

    func stop() {
        stopInternal()
        hasContent       = false
        currentArticleId = nil
    }

    // MARK: – Spracherkennung

    static func detectLanguage(text: String) -> String {
        let supported = ["de", "en", "es", "fr", "it"]
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(text.prefix(500)))
        if let lang = recognizer.dominantLanguage?.rawValue {
            let prefix = String(lang.prefix(2)).lowercased()
            if supported.contains(prefix) { return prefix }
        }
        if let sys = Locale.preferredLanguages.first {
            let prefix = String(sys.prefix(2)).lowercased()
            if supported.contains(prefix) { return prefix }
        }
        return "de"
    }

    // MARK: – Private: Stopp

    private func stopInternal() {
        downloadWorkTask?.cancel()
        downloadWorkTask = nil

        stallTimer?.invalidate()
        stallTimer = nil

        if let obs = timeObserver {
            player?.removeTimeObserver(obs)
            timeObserver = nil
        }

        if let obs = endObserver {
            NotificationCenter.default.removeObserver(obs)
            endObserver = nil
        }

        sessionObservers.forEach { NotificationCenter.default.removeObserver($0) }
        sessionObservers = []

        player?.pause()
        player     = nil
        playerItem = nil

        if let url = tempFileURL {
            try? FileManager.default.removeItem(at: url)
            tempFileURL = nil
        }

        isLoading        = false
        isPlaying        = false
        isPaused         = false
        elapsed          = 0
        downloadProgress = 0
        downloadIsDone   = false
        isRefreshing     = false
        receivedBytes    = 0
        itemBytes        = 0
        isWaitingForData = false
        pausedTicks      = 0
        loadingStep      = ""
    }

    // MARK: – Private: Download + progressives Abspielen

    // nonisolated: läuft auf dem cooperative Thread Pool, nicht auf dem MainActor.
    // Alle Schreibzugriffe auf @Published-Properties und MainActor-only-Objekte
    // (stallTimer, player, …) erfolgen explizit per await MainActor.run { }.
    private nonisolated func doStart(articleId: Int, lang: String, spot: ReadAloudSpot?, authHeader: String) async {

        // ── 1. Stream-URL aufbauen ────────────────────────────────────────────
        let streamUrl: URL
        do {
            // ttsStreamURL ist nonisolated → kein unnötiger Actor-Hop
            streamUrl = try MerlinAPI.shared.ttsStreamURL(articleId: articleId, lang: lang, spot: spot)
        } catch {
            await MainActor.run {
                self.isLoading    = false
                self.errorMessage = L("tts.error.notConfigured")
            }
            return
        }

        guard !authHeader.isEmpty else {
            await MainActor.run {
                self.isLoading    = false
                self.errorMessage = L("tts.error.missingCredentials")
            }
            return
        }

        await MainActor.run { self.loadingStep = L("tts.step.sendingText") }

        // ── 2. AVAudioSession ─────────────────────────────────────────────────
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            await MainActor.run {
                self.isLoading    = false
                self.errorMessage = String(format: L("tts.error.audioSession"), error.localizedDescription)
            }
            return
        }

        // ── 3. Leere Temp-Datei anlegen ───────────────────────────────────────
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("merlin-tts-\(UUID().uuidString).mp3")
        FileManager.default.createFile(atPath: tempURL.path, contents: nil)
        await MainActor.run { self.tempFileURL = tempURL }

        guard let fh = try? FileHandle(forWritingTo: tempURL) else {
            await MainActor.run {
                self.isLoading    = false
                self.errorMessage = L("tts.error.tempFile")
            }
            return
        }

        // ── 4. HTTP-Request ───────────────────────────────────────────────────
        var request = URLRequest(url: streamUrl, timeoutInterval: 3600)
        request.setValue(authHeader, forHTTPHeaderField: "Authorization")

        guard !Task.isCancelled else { fh.closeFile(); return }

        let asyncBytes: URLSession.AsyncBytes
        let response:   URLResponse
        do {
            (asyncBytes, response) = try await URLSession.shared.bytes(for: request)
        } catch {
            fh.closeFile()
            if (error as NSError).code == NSURLErrorCancelled { return }
            await MainActor.run {
                self.isLoading    = false
                self.errorMessage = String(format: L("tts.error.download"), error.localizedDescription)
            }
            return
        }

        guard !Task.isCancelled else { fh.closeFile(); return }

        // ── 5. HTTP-Status prüfen ─────────────────────────────────────────────
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            fh.closeFile()
            await MainActor.run {
                self.isLoading    = false
                self.errorMessage = String(format: L("tts.error.server"), http.statusCode)
            }
            return
        }

        let expectedBytes = (response as? HTTPURLResponse)?.expectedContentLength ?? -1

        // Der Server schätzt die Länge aus dem Text, das ist genauer als die Lesezeit.
        if let header = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "X-Merlin-Audio-Duration"),
           let seconds = Double(header), seconds > 0 {
            await MainActor.run {
                guard !Task.isCancelled else { return }
                self.totalDuration = seconds * 1000
            }
        }

        // ── 6. Bytes in Temp-Datei streamen; nach Schwellwert Wiedergabe starten
        //
        // Läuft vollständig off-MainActor: fh.write() und buf.append() blockieren
        // nie den UI-Thread. MainActor.run wird nur für UI-Updates aufgerufen
        // (einmal pro 8-KB-Chunk, damit AVPlayer die Daten möglichst früh sieht).
        //
        // Warum 8-KB-Blöcke?
        //   Der Schwellwert wird nur nach jedem Block geprüft. Große Blöcke
        //   würden den Wiedergabestart über den Schwellwert hinaus verzögern.
        var totalReceived:     Int64 = 0
        var playbackStarted          = false
        var firstChunkReceived       = false
        var downloadStartedAt        = Date()
        var buf                      = Data(capacity: 8_192)

        func flush() {
            guard !buf.isEmpty else { return }
            fh.write(buf)
            totalReceived += Int64(buf.count)
            buf.removeAll(keepingCapacity: true)
        }

        do {
            for try await byte in asyncBytes {
                guard !Task.isCancelled else { break }
                buf.append(byte)

                if buf.count >= 8_192 {
                    flush()
                    let written = totalReceived
                    await MainActor.run {
                        guard !Task.isCancelled else { return }
                        self.receivedBytes = written
                    }

                    // Beim ersten Chunk: Schritt "Audio wird generiert" anzeigen
                    if !firstChunkReceived {
                        firstChunkReceived  = true
                        downloadStartedAt   = Date()
                        await MainActor.run { self.loadingStep = L("tts.step.generatingAudio") }
                    }

                    // Download-Rate (KB/s) alle 32 KB loggen
                    if totalReceived % 32_768 == 0 {
                        let secs = max(Date().timeIntervalSince(downloadStartedAt), 0.001)
                        let kbps = Double(totalReceived) / secs / 1024
                        print("[PiperAudio] Download: \(totalReceived / 1024) KB, \(String(format: "%.0f", kbps)) KB/s")
                    }

                    // Ladefortschritt (nur wenn Content-Length bekannt)
                    if expectedBytes > 0 {
                        let progress = min(Double(totalReceived) / Double(expectedBytes), 0.99)
                        await MainActor.run { self.downloadProgress = progress }
                    }

                    // Wiedergabe starten sobald genug Puffer da ist
                    if !playbackStarted && totalReceived >= playbackThreshold {
                        playbackStarted = true
                        let secs = max(Date().timeIntervalSince(downloadStartedAt), 0.001)
                        print("[PiperAudio] Playback start nach \(String(format: "%.1f", secs)) s, \(totalReceived / 1024) KB empfangen")
                        await MainActor.run { self.beginPlayback(url: tempURL) }
                    }
                }
            }
        } catch {
            // Netzwerkfehler oder Task-Abbruch – mit vorhandenen Daten weitermachen,
            // den Abbruch aber im Panel anzeigen statt ihn als Ende auszugeben.
            if !Task.isCancelled {
                let message = String(format: L("tts.error.download"), error.localizedDescription)
                await MainActor.run { self.errorMessage = message }
            }
        }

        flush()
        fh.closeFile()

        guard !Task.isCancelled else { return }

        // Exakte Dauer aus der fertigen Datei lesen: die Bitrate legt der Server fest.
        let asset = AVURLAsset(url: tempURL, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let exactSeconds = (try? await asset.load(.duration))?.seconds

        guard !Task.isCancelled else { return }

        await MainActor.run {
            self.receivedBytes    = totalReceived
            self.downloadIsDone   = true
            self.downloadProgress = 1.0
            if let exactSeconds, exactSeconds.isFinite, exactSeconds > 0 {
                self.totalDuration = exactSeconds * 1000
            }

            // Artikel war kürzer als der Puffer → jetzt starten
            if !playbackStarted && totalReceived > 0 {
                self.beginPlayback(url: tempURL)
            }
            if totalReceived == 0 { self.isLoading = false }
        }
    }

    // MARK: – Gespeicherte Datei abspielen

    private func playStored(_ file: URL) {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            isLoading    = false
            errorMessage = String(format: L("tts.error.audioSession"), error.localizedDescription)
            return
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int64) ?? nil
        receivedBytes    = size ?? 0
        downloadIsDone   = true
        downloadProgress = 1.0
        // tempFileURL bleibt leer: stop() darf die gespeicherte Datei nicht löschen.
        beginPlayback(url: file)
        downloadWorkTask = Task { [weak self] in
            let asset = AVURLAsset(url: file, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
            guard let seconds = (try? await asset.load(.duration))?.seconds,
                  seconds.isFinite, seconds > 0, !Task.isCancelled else { return }
            self?.totalDuration = seconds * 1000
        }
    }

    // MARK: – AVPlayer starten

    private func beginPlayback(url: URL) {
        let item   = AVPlayerItem(url: url)
        playerItem = item

        let avp = AVPlayer(playerItem: item)
        player  = avp

        // Fortschritts-Observer (0,25-Sekunden-Takt)
        // Closure läuft auf queue: .main → assumeIsolated teilt das dem Compiler mit.
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = avp.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, self.isPlaying else { return }
                self.elapsed = time.seconds * 1000   // → Millisekunden
                // War die Schätzung zu kurz, nicht über die angezeigte Länge hinauszählen.
                if !self.downloadIsDone, let total = self.totalDuration, self.elapsed > total {
                    self.totalDuration = self.elapsed
                }
            }
        }

        itemBytes = receivedBytes
        observeEnd(of: item)
        observeAudioSession()

        isLoading = false
        isPlaying = true
        avp.play()
        startStallTimer()
    }

    private func observeEnd(of item: AVPlayerItem) {
        if let obs = endObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        // queue: .main → assumeIsolated
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue:  .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleItemEnd() }
        }
    }

    /// Anruf, Wecker, Kopfhörer abgezogen: in den Pausenzustand wechseln, damit
    /// der Stall-Timer die Wiedergabe nicht von sich aus wieder anwirft.
    private func observeAudioSession() {
        let center = NotificationCenter.default
        sessionObservers.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard raw == AVAudioSession.InterruptionType.began.rawValue else { return }
            MainActor.assumeIsolated { self?.pause() }
        })
        sessionObservers.append(center.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
        ) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            guard raw == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
            MainActor.assumeIsolated { self?.pause() }
        })
    }

    /// Das aktuelle Item ist durchgelaufen. Das heißt nur dann „fertig“, wenn die
    /// Datei seit dem Öffnen nicht mehr gewachsen ist und der Download beendet ist.
    private func handleItemEnd() {
        guard isPlaying, !isRefreshing else { return }
        let newBytes = receivedBytes - itemBytes

        if newBytes >= reloadThreshold || (downloadIsDone && newBytes > 0) {
            refreshPlayerItem()
        } else if downloadIsDone {
            finishPlayback()
        } else {
            isWaitingForData = true   // der Stall-Timer versucht es erneut
        }
    }

    private func finishPlayback() {
        if errorMessage == nil {
            stop()
        } else {
            // Download war abgebrochen: Panel mit Fehlermeldung stehen lassen.
            stallTimer?.invalidate()
            stallTimer = nil
            isPlaying  = false
            isPaused   = false
        }
    }

    // MARK: – Nachladen bei wachsender Datei

    /// Erstellt das AVPlayerItem neu, damit AVPlayer die seit dem letzten
    /// Öffnen neu geschriebenen Bytes sieht, und setzt die Wiedergabe nahtlos
    /// an der aktuellen Position fort.
    ///
    /// Warum replaceCurrentItem statt play()?
    ///   AVPlayer liest die Dateigröße beim Öffnen ein und behandelt die
    ///   Datei als statisch. Ein einfaches play() nach AVPlayerItemDidPlayToEndTime
    ///   startet die Wiedergabe nicht neu — der Player glaubt, er sei am Ende.
    ///   replaceCurrentItem zwingt AVPlayer, die Datei mit der aktuellen Größe
    ///   neu zu öffnen und die zwischenzeitlich geschriebenen Bytes zu sehen.
    private func refreshPlayerItem() {
        // Verhindert parallele Aufrufe, falls AVPlayerItemDidPlayToEndTime
        // mehrfach feuert bevor der Seek abgeschlossen ist.
        guard !isRefreshing else { return }
        guard let url = tempFileURL, let avp = player else { return }

        isRefreshing     = true
        isWaitingForData = false
        pausedTicks      = 0

        // Exakte Wiedergabeposition VOR replaceCurrentItem sichern.
        // Nach replaceCurrentItem setzt AVPlayer currentTime() auf 0 zurück —
        // deshalb MUSS der Capture hier am Anfang erfolgen, bevor das Item
        // ausgetauscht wird. self.elapsed (0,25-s-Timer) kann bis zu 250 ms
        // hinter der echten Position liegen; avp.currentTime() ist exakt.
        let captured   = avp.currentTime()
        let resumeTime = captured.isNumeric
            ? captured
            : CMTime(seconds: max(0, elapsed / 1000), preferredTimescale: 600)

        let newItem = AVPlayerItem(url: url)
        playerItem  = newItem
        itemBytes   = receivedBytes
        observeEnd(of: newItem)

        avp.replaceCurrentItem(with: newItem)

        // Exaktes Seeking mit toleranceBefore/After: .zero erzwingen.
        // Der Standard-seek(to:) darf laut AVFoundation-Doku mit einer
        // positiven toleranceAfter überspringen — konkret bis zur nächsten
        // MP3-Frame-Grenze (~26 ms). Das reicht, um hörbar Wörter zu
        // überspringen. Mit .zero sucht AVPlayer den exakten Frame.
        //
        // Zusätzlich 80 ms zurücksetzen: Bei CBR-MP3 endet AVPlayer immer
        // am Ende eines vollständig decodierten Frames. Das neue Item startet
        // am selben Frame-Anfang — ein kleiner Overlap ist unhörbar,
        // ein Skip hingegen klar wahrnehmbar.
        let safeResume = CMTimeSubtract(resumeTime,
                                        CMTime(seconds: 0.08, preferredTimescale: 600))
        let finalResume = CMTimeMaximum(safeResume, .zero)

        avp.seek(to: finalResume,
                 toleranceBefore: .zero,
                 toleranceAfter:  .zero) { [weak self] finished in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isRefreshing = false
                guard self.isPlaying else { return }

                if finished {
                    self.player?.play()
                } else {
                    // Seek wurde abgebrochen – passiert wenn replaceCurrentItem
                    // während eines laufenden Seeks erneut aufgerufen wird, oder
                    // wenn das Item die Zielposition (noch) nicht kennt.
                    // Fallback: Standard-seek mit lockerer Toleranz, um sicherzustellen
                    // dass wir nicht auf Position 0 landen.
                    print("[PiperAudio] Seek abgebrochen, Fallback-Seek zu \(finalResume.seconds) s")
                    self.player?.seek(to: finalResume) { [weak self] _ in
                        MainActor.assumeIsolated {
                            guard let self, self.isPlaying else { return }
                            self.player?.play()
                        }
                    }
                }
            }
        }
    }

    /// Läuft während der gesamten Wiedergabe, auch nach Ende des Downloads: Alle
    /// 2 Sekunden prüfen, ob der Player steht, obwohl wir spielen wollen.
    private func startStallTimer() {
        stallTimer?.invalidate()
        pausedTicks = 0
        // Timer feuert immer auf dem Main Runloop → assumeIsolated.
        // 'timer'-Parameter wird auf '_' gesetzt, da Timer kein Sendable ist
        // und nicht in die assumeIsolated-Closure übergeben werden darf.
        // Invalidierung läuft stattdessen über self.stallTimer.
        stallTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkStall() }
        }
    }

    private func checkStall() {
        guard isPlaying, !isRefreshing, let p = player else { return }

        if isWaitingForData {
            handleItemEnd()
            return
        }

        guard p.timeControlStatus == .paused else {
            pausedTicks = 0
            return
        }

        pausedTicks += 1
        // Steht der Player auch nach erneutem play() noch (oder ist das Item
        // fehlgeschlagen) und gibt es neue Daten, die Datei neu öffnen.
        if (pausedTicks > 1 || playerItem?.status == .failed), receivedBytes > itemBytes {
            refreshPlayerItem()
        } else {
            print("[PiperAudio] Stall bei \(Int(elapsed)) ms – play() erneut")
            p.play()
        }
    }
}
