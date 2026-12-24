import Foundation
import Network

/// Pushes the per-article reading position to the server: throttled while
/// reading, immediately on reader close / backgrounding, and again once
/// connectivity returns if a push failed.
///
/// Like `SettingsSyncQueue`, the local store (`PreferencesStore`) is the source
/// of truth and the push is fire-and-forget — a flaky connection must never
/// block closing the reader. This queue remembers the latest position *owed*
/// to the server per article (a dictionary keyed by id, last-write-wins: any
/// number of scrolls collapse into one pending push).
///
/// Request discipline (see the Apache logs from 2026-12-17: ~11,000 requests a
/// day, 94 % of them 404s for 28 deleted articles, plus ~1 PUT per second
/// while scrolling):
/// - **Permanent 4xx are dropped.** 404/410 (article deleted or not visible)
///   and any other 4xx except 408/429 can never succeed by retrying, so the
///   entry is discarded instead of being re-sent on every pass.
/// - **Throttle.** While reading, at most one pass every `pushInterval`
///   seconds; positions that barely changed since the last successful push
///   are not queued at all. Closing the reader / backgrounding flushes.
/// - **Single flight.** Only one pass runs at a time.
/// - **Exponential backoff.** After a failed pass the next one waits
///   1 s, 2 s, 4 s … capped at `maxBackoff`. Server-side failures (5xx, 408,
///   429) count against `maxFailures` per entry, after which it is dropped.
///   Offline/network errors don't count (the position must survive a long
///   offline stretch) and end the pass early instead of timing out once per
///   entry; the network monitor retries on the next real reconnect.
final class ProgressSyncQueue: @unchecked Sendable {

    /// Leseposition (Fraktion 0…1).
    static let shared = ProgressSyncQueue(key: "merlin_progress_pending_v1", minChange: 0.005) { id, value, updatedAt in
        try await MerlinAPI.shared.updateProgress(id, progress: value, updatedAt: updatedAt)
    }

    /// Wiedergabeposition von Audio/Video (Sekunden), gleiche Regeln wie die Leseposition.
    static let media = ProgressSyncQueue(key: "merlin_media_pending_v1", minChange: 1) { id, value, updatedAt in
        try await MerlinAPI.shared.updateMediaPosition(id, position: value, updatedAt: updatedAt)
    }

    private struct Pending: Codable {
        var progress: Double
        var updatedAt: Int
        /// Failed attempts with a server-side (retryable) error. Optional so
        /// entries written by older app versions still decode.
        var failures: Int?
    }

    /// Minimum seconds between two passes while the reader is scrolling.
    static let pushInterval: TimeInterval = 15
    private static let baseBackoff: TimeInterval = 1
    private static let maxBackoff: TimeInterval = 300
    /// Server-side failures per entry before it is given up.
    private static let maxFailures = 10

    /// JSON object keys must be strings, so the pending map is keyed by
    /// `String(articleId)` and converted at the boundary.
    private let key: String
    /// Positions closer than this to the last pushed one are not worth a request.
    private let minChange: Double
    private let send: @Sendable (Int, Double, Int) async throws -> Void
    private let defaults = UserDefaults.standard
    /// Guards the persisted map and all in-memory state below. Never held
    /// across an `await`.
    private let lock = NSLock()
    private var monitor: NWPathMonitor?

    private var isPushing = false
    /// A flush was requested while a pass was running; run one more pass.
    private var flushRequested = false
    private var lastPassStart: Date = .distantPast
    /// No pass before this time (exponential backoff after a failed pass).
    private var notBefore: Date = .distantPast
    private var consecutiveFailedPasses = 0
    private var scheduled: Task<Void, Never>?
    /// Last position the server confirmed per article (this app run only).
    private var lastPushed: [Int: Double] = [:]
    private var wasOnline: Bool?

    private init(key: String, minChange: Double,
                 send: @escaping @Sendable (Int, Double, Int) async throws -> Void) {
        self.key = key
        self.minChange = minChange
        self.send = send
        startMonitoring()
    }

    /// Whether any position is still owed to the server.
    var isDirty: Bool {
        lock.lock(); defer { lock.unlock() }
        return !load().isEmpty
    }

    /// Verwirft alle ausstehenden Lesepositionen, z. B. beim Abmelden.
    func removeAll() {
        lock.lock(); defer { lock.unlock() }
        defaults.removeObject(forKey: key)
        lastPushed.removeAll()
        scheduled?.cancel()
        scheduled = nil
        consecutiveFailedPasses = 0
        notBefore = .distantPast
    }

    // MARK: – Public API

    /// Records the latest position owed to the server for `articleId`
    /// (last-write-wins). Skipped when nothing is pending for the article and
    /// the position hardly differs from what the server already has.
    func enqueue(articleId: Int, progress: Double, updatedAt: Int) {
        lock.lock(); defer { lock.unlock() }
        var dict = load()
        let idStr = String(articleId)
        if dict[idStr] == nil, let pushed = lastPushed[articleId],
           abs(pushed - progress) < minChange {
            return
        }
        dict[idStr] = Pending(progress: progress, updatedAt: updatedAt, failures: nil)
        store(dict)
    }

    /// Call while reading: pushes at most once per `pushInterval` (and not
    /// during a backoff); otherwise schedules a single deferred pass.
    func pushSoon() {
        let delay: TimeInterval? = {
            lock.lock(); defer { lock.unlock() }
            guard !load().isEmpty else { return nil }
            let due = max(lastPassStart.addingTimeInterval(Self.pushInterval), notBefore)
            return max(0, due.timeIntervalSinceNow)
        }()
        guard let delay else { return }
        if delay == 0 {
            Task { await self.runPass() }
        } else {
            schedule(after: delay)
        }
    }

    /// Call on reader close / backgrounding: pushes now unless a backoff is
    /// running. If a pass is in flight, one more follows right after it.
    func flush() {
        Task { await self.runPass(isFlush: true) }
    }

    /// Kept for callers that just want "push whatever is owed" (same as `flush`).
    func retryIfNeeded() async {
        await runPass(isFlush: true)
    }

    // MARK: – Pass

    private enum Outcome {
        case pushed
        /// Will never succeed (404, 410, other 4xx): drop the entry.
        case discard
        /// Server-side, may recover (5xx, 408, 429): keep, count the failure.
        case retryLater
        /// Offline, logged out, misconfigured: keep, end the pass now.
        case stop
    }

    private static func classify(_ error: Error) -> Outcome {
        switch error {
        case MerlinAPIError.notFound:
            return .discard
        case MerlinAPIError.serverError(let code):
            if code == 408 || code == 429 || code >= 500 { return .retryLater }
            if (400..<500).contains(code) { return .discard }
            return .retryLater
        default:
            return .stop
        }
    }

    private func runPass(isFlush: Bool = false) async {
        guard beginPass(isFlush: isFlush) else { return }

        var failed = false
        for (idStr, entry) in pendingSnapshot() {
            guard let id = Int(idStr) else { remove(idStr); continue }
            let outcome: Outcome
            do {
                try await send(id, entry.progress, entry.updatedAt)
                outcome = .pushed
            } catch {
                outcome = Self.classify(error)
            }
            switch outcome {
            case .pushed:
                markPushed(idStr, id: id, entry: entry)
            case .discard:
                remove(idStr)
            case .retryLater:
                failed = true
                countFailure(idStr, pushedUpdatedAt: entry.updatedAt)
            case .stop:
                failed = true
            }
            if outcome == .stop { break }
        }

        endPass(failed: failed)
    }

    /// Returns false if a pass is already running or a backoff is active.
    private func beginPass(isFlush: Bool) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if isPushing {
            if isFlush { flushRequested = true }
            return false
        }
        guard Date() >= notBefore, !load().isEmpty else { return false }
        isPushing = true
        flushRequested = false
        lastPassStart = Date()
        scheduled?.cancel()
        scheduled = nil
        return true
    }

    private func endPass(failed: Bool) {
        let next: TimeInterval? = {
            lock.lock(); defer { lock.unlock() }
            isPushing = false
            let remaining = !load().isEmpty
            if failed {
                consecutiveFailedPasses += 1
                let backoff = min(Self.baseBackoff * pow(2, Double(consecutiveFailedPasses - 1)), Self.maxBackoff)
                notBefore = Date().addingTimeInterval(backoff)
                flushRequested = false
                // Retry server-side failures after the backoff while the app
                // runs. For offline errors this is harmless too: the pass
                // ends after the first request, and backoff keeps growing.
                return remaining ? backoff : nil
            }
            consecutiveFailedPasses = 0
            notBefore = .distantPast
            if remaining && flushRequested {
                flushRequested = false
                return 0
            }
            return nil
        }()
        guard let next else { return }
        if next == 0 {
            Task { await self.runPass(isFlush: true) }
        } else {
            schedule(after: next)
        }
    }

    private func schedule(after delay: TimeInterval) {
        lock.lock(); defer { lock.unlock() }
        guard scheduled == nil else { return }
        scheduled = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            self.clearScheduled()
            await self.runPass()
        }
    }

    private func clearScheduled() {
        lock.lock(); defer { lock.unlock() }
        scheduled = nil
    }

    // MARK: – Locked helpers (`NSLock` must not be held across an `await`)

    private func pendingSnapshot() -> [String: Pending] {
        lock.lock(); defer { lock.unlock() }
        return load()
    }

    /// Drops the entry unless it was superseded by a newer `enqueue` during
    /// the await (that newer value goes out on the next pass).
    private func markPushed(_ idStr: String, id: Int, entry: Pending) {
        lock.lock(); defer { lock.unlock() }
        lastPushed[id] = entry.progress
        var dict = load()
        if let current = dict[idStr], current.updatedAt <= entry.updatedAt {
            dict.removeValue(forKey: idStr)
            store(dict)
        }
    }

    private func remove(_ idStr: String) {
        lock.lock(); defer { lock.unlock() }
        var dict = load()
        guard dict.removeValue(forKey: idStr) != nil else { return }
        store(dict)
    }

    /// Counts a server-side failure; gives the entry up after `maxFailures`.
    /// A newer position enqueued meanwhile starts over with zero failures.
    private func countFailure(_ idStr: String, pushedUpdatedAt: Int) {
        lock.lock(); defer { lock.unlock() }
        var dict = load()
        guard var current = dict[idStr], current.updatedAt <= pushedUpdatedAt else { return }
        let failures = (current.failures ?? 0) + 1
        if failures >= Self.maxFailures {
            dict.removeValue(forKey: idStr)
        } else {
            current.failures = failures
            dict[idStr] = current
        }
        store(dict)
    }

    // MARK: – Persistence (caller holds `lock`)

    private func load() -> [String: Pending] {
        guard let data = defaults.data(forKey: key),
              let dict = try? JSONDecoder().decode([String: Pending].self, from: data) else { return [:] }
        return dict
    }

    private func store(_ dict: [String: Pending]) {
        if dict.isEmpty {
            defaults.removeObject(forKey: key)
        } else {
            defaults.set(try? JSONEncoder().encode(dict), forKey: key)
        }
    }

    // MARK: – Network monitoring

    /// Retries only on a real offline → online transition (and once at
    /// launch). `NWPathMonitor` also reports Wi-Fi/cellular handovers and
    /// interface changes while staying online; those must not trigger a pass.
    private func startMonitoring() {
        let m = NWPathMonitor()
        monitor = m
        m.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let online = path.status == .satisfied
            guard self.noteConnectivity(online) else { return }
            Task { await self.runPass(isFlush: true) }
        }
        m.start(queue: DispatchQueue(label: "dev.merlin.progress-netmonitor", qos: .utility))
    }

    /// Returns true when the device just came (back) online. A reconnect ends
    /// any backoff that offline errors built up.
    private func noteConnectivity(_ online: Bool) -> Bool {
        lock.lock(); defer { lock.unlock() }
        let cameOnline = online && wasOnline != true
        wasOnline = online
        if cameOnline {
            consecutiveFailedPasses = 0
            notBefore = .distantPast
        }
        return cameOnline
    }
}
