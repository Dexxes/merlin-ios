import Foundation
import Observation
#if canImport(MerlinShared)
import MerlinShared
#endif

/// Stand der Ersteinrichtung: welcher Bildschirm beim Start zu zeigen ist und
/// ob die Hinweiskarte im Reader schon zu sehen war.
///
/// Ablauf: Willkommen → Anmelden → Einrichten → Erster Artikel → Hauptansicht
/// (dort die App-Tour). Wer die Einrichtung hinter sich hat und sich abmeldet,
/// sieht nur noch „Anmelden“.
@MainActor
@Observable
final class FirstRunStore {
    static let shared = FirstRunStore()

    enum Screen: String { case welcome, connect, setup, article, main }

    private(set) var screen: Screen = .welcome

    private enum Key {
        /// Bestandsnutzer wurden beim ersten Start dieser Version erkannt.
        static let checked     = "merlin_first_run_checked"
        static let step        = "merlin_first_run_step"
        static let completed   = "merlin_first_run_done"
        static let address     = "merlin_first_run_server_url"
        static let tourDone    = "merlin_tour_done"
        static let readerHints = "merlin_reader_hints_done"
    }

    private let defaults = UserDefaults.standard

    private init() {
        markExistingUserIfNeeded()
        screen = resolve()
    }

    /// Einmalig: Wer angemeldet ist oder die Tour schon kennt, bekommt nach dem
    /// Update nichts Neues zu sehen.
    private func markExistingUserIfNeeded() {
        guard !defaults.bool(forKey: Key.checked) else { return }
        if CredentialsStore.shared.isConfigured || defaults.bool(forKey: Key.tourDone) {
            defaults.set(true, forKey: Key.completed)
            defaults.set(true, forKey: Key.tourDone)
            defaults.set(true, forKey: Key.readerHints)
        }
        defaults.set(true, forKey: Key.checked)
    }

    private func resolve() -> Screen {
        let step = defaults.string(forKey: Key.step).flatMap(Screen.init(rawValue:)) ?? .welcome
        guard CredentialsStore.shared.isConfigured else {
            return isCompleted || step == .connect ? .connect : .welcome
        }
        if isCompleted { return .main }
        return step == .article ? .article : .setup
    }

    /// War der Schlüsselbund beim Start nicht lesbar (Start im Hintergrund bei
    /// gesperrtem Gerät), beim Öffnen erneut nachsehen.
    func refresh() {
        guard screen == .welcome || screen == .connect, CredentialsStore.shared.isConfigured else { return }
        screen = resolve()
    }

    var isCompleted: Bool { defaults.bool(forKey: Key.completed) }

    func go(_ next: Screen) {
        defaults.set(next.rawValue, forKey: Key.step)
        screen = next
    }

    /// Einrichtung abgeschlossen; die Tour startet in der Hauptansicht.
    func finish() {
        defaults.set(true, forKey: Key.completed)
        screen = .main
    }

    func didLogin() {
        if isCompleted {
            screen = .main
        } else {
            go(.setup)
        }
    }

    func didLogout() {
        defaults.set(true, forKey: Key.completed)
        defaults.set(true, forKey: Key.tourDone)
        defaults.removeObject(forKey: Key.address)
        screen = .connect
    }

    /// Zuletzt eingegebene Server-Adresse.
    var serverAddress: String {
        get { defaults.string(forKey: Key.address) ?? "https://" }
        set { defaults.set(newValue, forKey: Key.address) }
    }

    var readerHintsSeen: Bool {
        get { defaults.bool(forKey: Key.readerHints) }
        set { defaults.set(newValue, forKey: Key.readerHints) }
    }
}

// MARK: – Server-Einstellungen

@MainActor
enum ServerSettings {
    /// Holt die Einstellungen vom Server ("Server gewinnt"). `false`, wenn der
    /// Abruf scheitert.
    static func pull() async -> Bool {
        guard let settings = try? await MerlinAPI.shared.getSettings() else { return false }
        PreferencesStore.shared.loadFromServer(settings)
        await GeniosLibraryStore.shared.refresh()
        RetentionStore.shared.apply(settings)
        return true
    }
}

// MARK: – Ohne Anmeldung geteilte Links

/// Speichert die Links, die die Share-Extension ohne Anmeldung gemerkt hat.
@MainActor
enum PendingShareSaver {
    private static var isRunning = false

    static func run(viewModel: ArticlesViewModel) async {
        guard !isRunning, CredentialsStore.shared.isConfigured,
              let defaults = PendingShare.sharedDefaults else { return }
        isRunning = true
        defer { isRunning = false }

        var saved = false
        for link in PendingShare.links(in: defaults) {
            do {
                _ = try await MerlinAPI.shared.createArticle(url: link)
                PendingShare.remove(link, from: defaults)
                saved = true
            } catch {
                // Nicht unterstützte Seiten verwerfen; alles andere beim nächsten Mal erneut.
                guard case MerlinAPIError.unsupportedSite = error else { break }
                PendingShare.remove(link, from: defaults)
                viewModel.error = error.localizedDescription
            }
        }
        if saved, FirstRunStore.shared.screen == .main {
            await viewModel.load()
        }
    }
}
