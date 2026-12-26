import Foundation
import UserNotifications
#if canImport(MerlinShared)
import MerlinShared
#endif

// MARK: – Error

enum ReminderError: LocalizedError {
    case permissionDenied

    var errorDescription: String? {
        L("reminders.error.permissionDenied")
    }
}

// MARK: – Service

/// Manages article reminders: persists them to disk (JSON, same pattern as
/// ArticleCacheService) and schedules / cancels local notifications via
/// UNUserNotificationCenter.
///
/// Reminders apply to all devices: `sync()` sends local changes (`dirty`) to
/// the server, takes over its list and schedules the notifications for it. The
/// server does not notify by itself. Against a server without the routes
/// everything stays local.
actor ReminderService {

    static let shared = ReminderService()
    private init() {}

    // MARK: – In-memory store (loaded lazily from disk)

    private var reminders: [UUID: Reminder] = [:]
    private var isLoaded = false
    private var syncTask: Task<Void, Never>?

    /// Why the last sync did not reach the server, nil after a successful one.
    private(set) var lastSyncError: String?

    // MARK: – Disk location

    private var storeURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory,
                                           in: .userDomainMask)[0]
            .appendingPathComponent("merlin", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir,
                                                 withIntermediateDirectories: true)
        return dir.appendingPathComponent("reminders.json")
    }

    // MARK: – Public API

    /// Pending reminders and those due for less than an hour, soonest first.
    func all() -> [Reminder] {
        loadIfNeeded()
        return reminders.values
            .filter { $0.status == .pending && !ReminderNotification.isExpired($0.triggerAt) }
            .sorted { $0.triggerAt < $1.triggerAt }
    }

    /// The pending reminder for a specific article, or nil.
    func reminder(for articleId: Int) -> Reminder? {
        loadIfNeeded()
        return reminders.values.first {
            $0.articleId == articleId && $0.status == .pending && !ReminderNotification.isExpired($0.triggerAt)
        }
    }

    /// Requests notification permission (first time only), then schedules a
    /// local notification for `date` and syncs.
    ///
    /// If a pending reminder already exists for this article it is cancelled
    /// first, so calling schedule again acts as an update.
    func schedule(for article: Article, at date: Date) async throws {
        loadIfNeeded()

        let center = UNUserNotificationCenter.current()

        // Request permission if not yet determined
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            guard granted else { throw ReminderError.permissionDenied }
        } else if settings.authorizationStatus == .denied {
            throw ReminderError.permissionDenied
        }

        replace(articleId: article.id, title: article.displayTitle, at: date, dirty: true)
        saveToDisk()
        await sync()
    }

    /// Cancels the pending reminder for a specific article (no-op if none).
    func cancel(for articleId: Int) async {
        loadIfNeeded()
        guard let existing = reminder(for: articleId) else { return }
        cancelNotification(articleId: articleId)
        reminders[existing.id]?.status = .cancelled
        reminders[existing.id]?.dirty = true
        saveToDisk()
        await sync()
    }

    /// Entfernt alle Erinnerungen samt geplanter Mitteilungen, z. B. beim
    /// Abmelden: sie gehören zu Artikeln des bisherigen Kontos.
    func removeAll() async {
        loadIfNeeded()
        let center = UNUserNotificationCenter.current()
        // Auch die von der Share Extension geplanten, die hier noch unbekannt sind.
        let planned = await center.pendingNotificationRequests()
            .map(\.identifier)
            .filter { $0.hasPrefix(ReminderNotification.identifierPrefix) }
        let known = reminders.values.map { ReminderNotification.identifier(articleId: $0.articleId) }
        center.removePendingNotificationRequests(withIdentifiers: planned + known)
        await withdrawDelivered { _, _ in false }
        reminders = [:]
        try? FileManager.default.removeItem(at: storeURL)
        PreferencesStore.shared.remindersSynced = false
    }

    /// "Dismiss", or opening from a notification or a due list entry: the
    /// reminder with this time (Unix seconds) is done on all devices. One set
    /// anew in the meantime stays.
    func dismiss(articleId: Int, remindAt: Int) async {
        loadIfNeeded()
        let identifier = ReminderNotification.identifier(articleId: articleId)
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [identifier])

        let date = Date(timeIntervalSince1970: TimeInterval(remindAt))
        if let existing = reminders.values.first(where: {
            $0.articleId == articleId && Int($0.triggerAt.timeIntervalSince1970) == remindAt
        }) {
            if existing.status == .pending { cancelNotification(articleId: articleId) }
            reminders[existing.id]?.status = .cancelled
            reminders[existing.id]?.dirty = true
        } else {
            // Planned by the share extension and not synced here yet.
            if self.reminder(for: articleId) == nil { cancelNotification(articleId: articleId) }
            var done = Reminder(articleId: articleId, articleTitle: "", triggerAt: date)
            done.status = .cancelled
            reminders[done.id] = done
        }
        saveToDisk()
        await sync()
    }

    /// Reminders set on other devices stay silent without the permission, so
    /// the app asks for it as soon as there is one.
    func requestPermissionIfNeeded() async {
        guard !all().isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    // MARK: – Sync

    /// Errors (offline, logged out) keep the local state; the next run catches
    /// up. Runs one after another, the actor alone would interleave them.
    func sync() async {
        let previous = syncTask
        let task = Task {
            await previous?.value
            await performSync()
        }
        syncTask = task
        await task.value
    }

    private func performSync() async {
        guard CredentialsStore.shared.isConfigured else { return }
        loadIfNeeded()
        // Offline too, nothing older than an hour stays on screen.
        await withdrawDelivered { _, date in !ReminderNotification.isExpired(date) }
        do {
            // The list first: a server without the routes answers 404, then
            // everything stays local.
            _ = try await MerlinAPI.shared.getReminders()
        } catch MerlinAPIError.notFound {
            PreferencesStore.shared.remindersSynced = false
            lastSyncError = L("reminders.error.unsupported")
            return
        } catch {
            lastSyncError = error.localizedDescription
            return
        }
        PreferencesStore.shared.remindersSynced = true
        do {
            try await pushChanges()
            let remote = try await MerlinAPI.shared.getReminders().filter {
                !ReminderNotification.isExpired(Date(timeIntervalSince1970: TimeInterval($0.remindAt)))
            }
            apply(remote)
            await withdrawRemoved(remote)
            PreferencesStore.shared.reminderTimes = ReminderTimes(settings: try await MerlinAPI.shared.getSettings())
            lastSyncError = nil
        } catch {
            // Next run.
            lastSyncError = error.localizedDescription
        }
    }

    /// One rejected reminder must not hold back the others: the first error is
    /// thrown after all of them were tried.
    private func pushChanges() async throws {
        var failure: Error?
        for sent in reminders.values.filter({ $0.dirty == true }) {
            do {
                if sent.status == .cancelled {
                    // A due one is only deleted if it still has this time ("Dismiss").
                    let due = sent.triggerAt <= Date() ? Int(sent.triggerAt.timeIntervalSince1970) : nil
                    try await MerlinAPI.shared.deleteReminder(articleId: sent.articleId, remindAt: due)
                } else if sent.triggerAt > Date() {
                    // A time in the past is not accepted by the server.
                    try await MerlinAPI.shared.setReminder(
                        articleId: sent.articleId, remindAt: Int(sent.triggerAt.timeIntervalSince1970))
                }
            } catch MerlinAPIError.notFound {
                // The article is gone.
                cancelNotification(articleId: sent.articleId)
                reminders[sent.id]?.status = .cancelled
            } catch {
                failure = failure ?? error
                continue
            }
            // Changed again while sending: keep it dirty.
            if let current = reminders[sent.id], current.triggerAt == sent.triggerAt,
               current.status == sent.status || current.status == .cancelled && sent.status == .pending {
                reminders[sent.id]?.dirty = false
            }
            saveToDisk()
        }
        if let failure { throw failure }
    }

    private func apply(_ remote: [ServerReminder]) {
        let dirty = Set(reminders.values.filter { $0.dirty == true }.map(\.articleId))
        let pending = reminders.values.filter { $0.status == .pending }
        let now = Date()

        for item in remote where !dirty.contains(item.articleId) {
            let date = Date(timeIntervalSince1970: TimeInterval(item.remindAt))
            let title = (item.title?.isEmpty == false ? item.title : item.url) ?? "Merlin"
            let unchanged = pending.contains {
                $0.articleId == item.articleId && Int($0.triggerAt.timeIntervalSince1970) == item.remindAt
                    && $0.articleTitle == title
            }
            // Past ones are not created again: they already rang here or elsewhere.
            if !unchanged, date > now {
                replace(articleId: item.articleId, title: title, at: date, dirty: false)
            }
        }

        let listed = Set(remote.map(\.articleId))
        for reminder in pending where !listed.contains(reminder.articleId) && !dirty.contains(reminder.articleId) {
            cancelNotification(articleId: reminder.articleId)
            reminders[reminder.id]?.status = .cancelled
        }
        saveToDisk()
    }

    // MARK: – Internal

    /// Takes back notifications of reminders that were dismissed, changed or
    /// removed on another device.
    private func withdrawRemoved(_ remote: [ServerReminder]) async {
        let listed = Dictionary(remote.map { ($0.articleId, $0.remindAt) }, uniquingKeysWith: { first, _ in first })
        let unsent = Set(reminders.values.filter { $0.dirty == true && $0.status == .pending }.map(\.articleId))
        await withdrawDelivered { articleId, date in
            unsent.contains(articleId) || listed[articleId] == Int(date.timeIntervalSince1970)
        }
    }

    private func withdrawDelivered(_ keep: (Int, Date) -> Bool) async {
        let center = UNUserNotificationCenter.current()
        let gone = await center.deliveredNotifications().filter { notification in
            let info = notification.request.content.userInfo
            guard let articleId = info["articleId"] as? Int else { return false }
            // Notifications of older versions carry no time.
            let date = (info["remindAt"] as? Int).map { Date(timeIntervalSince1970: TimeInterval($0)) }
                ?? notification.date
            return !keep(articleId, date)
        }.map(\.request.identifier)
        center.removeDeliveredNotifications(withIdentifiers: gone)
    }

    private func replace(articleId: Int, title: String, at date: Date, dirty: Bool) {
        for old in reminders.values where old.articleId == articleId {
            if old.status == .pending { reminders[old.id]?.status = .cancelled }
            reminders[old.id]?.dirty = false
        }
        var reminder = Reminder(articleId: articleId, articleTitle: title, triggerAt: date)
        reminder.dirty = dirty
        reminders[reminder.id] = reminder
        scheduleNotification(reminder)
    }

    /// The completion-handler variant: awaiting here would let other calls in
    /// between while `apply` walks the list.
    private func scheduleNotification(_ reminder: Reminder) {
        UNUserNotificationCenter.current().add(
            ReminderNotification.request(
                articleId: reminder.articleId, title: reminder.articleTitle,
                body: L("reminders.notification.body"), date: reminder.triggerAt),
            withCompletionHandler: nil
        )
    }

    private func cancelNotification(articleId: Int) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(
            withIdentifiers: [ReminderNotification.identifier(articleId: articleId)])
    }

    // MARK: – Persistence

    private func loadIfNeeded() {
        guard !isLoaded else { return }
        isLoaded = true
        guard let data    = try? Data(contentsOf: storeURL),
              let decoded = try? JSONDecoder().decode([Reminder].self, from: data)
        else { return }
        for r in decoded { reminders[r.id] = r }
        migrate()
        // Planned by older versions without the buttons: plan again.
        for reminder in reminders.values where reminder.status == .pending && reminder.triggerAt > Date() {
            scheduleNotification(reminder)
        }
    }

    /// Reminders from versions without sync: their notifications carried the
    /// reminder's UUID. Reschedule under the article's identifier and upload.
    private func migrate() {
        let old = reminders.values.filter { $0.dirty == nil }
        guard !old.isEmpty else { return }
        for reminder in old {
            UNUserNotificationCenter.current()
                .removePendingNotificationRequests(withIdentifiers: [reminder.id.uuidString])
            let upload = reminder.status == .pending && reminder.triggerAt > Date()
            reminders[reminder.id]?.dirty = upload
            if upload { scheduleNotification(reminder) }
        }
        saveToDisk()
    }

    private func saveToDisk() {
        guard let data = try? JSONEncoder().encode(Array(reminders.values)) else { return }
        try? data.write(to: storeURL, options: .atomic)
    }
}
