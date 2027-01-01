import Foundation

/// Links, die ohne Anmeldung über das Teilen-Menü geschickt wurden. Die
/// Share-Extension merkt sie in der App-Group, die Hauptapp speichert sie nach
/// der Anmeldung.
public enum PendingShare {
    private static let key = "merlin_pending_share_links"

    public static func links(in defaults: UserDefaults) -> [String] {
        defaults.stringArray(forKey: key) ?? []
    }

    public static func add(_ link: String, to defaults: UserDefaults) {
        let all = links(in: defaults).filter { $0 != link } + [link]
        defaults.set(all, forKey: key)
    }

    public static func remove(_ link: String, from defaults: UserDefaults) {
        defaults.set(links(in: defaults).filter { $0 != link }, forKey: key)
    }

    public static func removeAll(from defaults: UserDefaults) {
        defaults.removeObject(forKey: key)
    }
}

#if canImport(Security)
extension PendingShare {
    /// `UserDefaults` der App-Group, die App und Extension teilen. Der Name wird
    /// wie beim Schlüsselbund bestimmt, weil xtool ihn umschreibt (siehe
    /// `KeychainAccessGroups`).
    public static var sharedDefaults: UserDefaults? {
        let group = SharedKeychain.provisionedAppGroups.first(where: KeychainAccessGroups.isMerlinAppGroup)
            ?? Bundle.main.bundleIdentifier.flatMap { KeychainAccessGroups.appGroupID(forBundleIdentifier: $0) }
        return group.flatMap { UserDefaults(suiteName: $0) }
    }
}
#endif
