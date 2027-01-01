import Foundation
import Observation
#if canImport(MerlinShared)
import MerlinShared
#endif

/// Bibliotheksausweise für „Bei Genios suchen“: die Liste vom Server
/// (zwischengespeichert) und die angehakten IDs (Einstellung `geniosLibraries`,
/// mit der Web-Oberfläche synchron).
///
/// Bewusst nicht Teil von `PreferencesStore.toServerDict()`: sonst überschriebe
/// jede andere gespeicherte Einstellung eine im Web geänderte Auswahl.
@MainActor
@Observable
final class GeniosLibraryStore {
    static let shared = GeniosLibraryStore()

    private(set) var libraries: [GeniosLibrary]
    private(set) var selectedIDs: [String]
    /// Warum die Liste zuletzt nicht geladen werden konnte; `nil` nach einem Erfolg.
    private(set) var loadError: String?

    private enum Key {
        static let libraries = "merlin_genios_library_list"
        static let selected  = "merlin_genios_libraries"
        /// Auswahl noch nicht beim Server angekommen.
        static let pending   = "merlin_genios_pending"
    }

    private let defaults = UserDefaults.standard

    private init() {
        let cached = defaults.data(forKey: Key.libraries)
        libraries = cached.flatMap { try? JSONDecoder().decode([GeniosLibrary].self, from: $0) } ?? []
        selectedIDs = GeniosSearch.selectedIDs(defaults.string(forKey: Key.selected) ?? "[]")
    }

    /// Die angehakten Bibliotheken in der Reihenfolge der Liste.
    var selected: [GeniosLibrary] {
        libraries.filter { selectedIDs.contains($0.id) }
    }

    /// Lädt Liste und Auswahl. Scheitert der Abruf, bleibt es beim
    /// Zwischengespeicherten und `loadError` nennt den Grund.
    func refresh() async {
        do {
            let list = try await MerlinAPI.shared.getGeniosLibraries()
            libraries = list
            loadError = nil
            defaults.set(try? JSONEncoder().encode(list), forKey: Key.libraries)
        } catch {
            loadError = error.localizedDescription
        }
        if defaults.bool(forKey: Key.pending) {
            await push()
        } else if let settings = try? await MerlinAPI.shared.getSettings() {
            apply(settings)
        }
    }

    /// Übernimmt die Auswahl vom Server.
    func apply(_ settings: [String: String]) {
        guard !defaults.bool(forKey: Key.pending), let value = settings["geniosLibraries"] else { return }
        defaults.set(value, forKey: Key.selected)
        selectedIDs = GeniosSearch.selectedIDs(value)
    }

    func toggle(_ id: String) {
        if selectedIDs.contains(id) {
            selectedIDs.removeAll { $0 == id }
        } else {
            selectedIDs.append(id)
        }
        let json = (try? JSONEncoder().encode(selectedIDs)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        defaults.set(json, forKey: Key.selected)
        defaults.set(true, forKey: Key.pending)
        Task { await push() }
    }

    /// Vergisst Liste, Auswahl und eine noch nicht übertragene Änderung
    /// (beim Abmelden).
    func reset() {
        for key in [Key.libraries, Key.selected, Key.pending] {
            defaults.removeObject(forKey: key)
        }
        libraries = []
        selectedIDs = []
        loadError = nil
    }

    private func push() async {
        let json = defaults.string(forKey: Key.selected) ?? "[]"
        do {
            try await MerlinAPI.shared.updateSettings(["geniosLibraries": json, "geniosAsked": "1"])
            // Zwischenzeitlich weiter geändert? Dann bleibt die Auswahl vorgemerkt.
            if defaults.string(forKey: Key.selected) ?? "[]" == json {
                defaults.set(false, forKey: Key.pending)
            }
        } catch {}
    }
}
