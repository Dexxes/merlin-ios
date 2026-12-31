import SwiftUI
import WebKit

struct SettingsView: View {
    // Callback wird nach erfolgreichem Login aufgerufen, nachdem dismiss() schon
    // ausgelöst wurde — für optionale Nachbereitung im aufrufenden View.
    var onLoginSuccess: (() -> Void)? = nil


    @Environment(\.dismiss) private var dismiss

    @State private var backendKind   = CredentialsStore.shared.backendKind
    @State private var nextcloudUrl  = CredentialsStore.shared.nextcloudUrl.isEmpty
                                         ? "https://"
                                         : CredentialsStore.shared.nextcloudUrl
    @State private var username      = CredentialsStore.shared.username
    @State private var appPassword   = CredentialsStore.shared.appPassword
    @State private var defaultFilter  = PreferencesStore.shared.defaultFilter
    @State private var progressEdge   = PreferencesStore.shared.progressEdge
    @State private var saveProgress   = PreferencesStore.shared.saveProgress
    @State private var resumeOnOpen   = PreferencesStore.shared.resumeOnOpen
    @State private var prefetchWifiOnly      = PreferencesStore.shared.prefetchImagesOnWifiOnly
    /// Slider braucht Double; Persistenz erfolgt als Int (siehe PreferencesStore.cacheRetentionDays).
    @State private var cacheRetentionDays    = Double(PreferencesStore.shared.cacheRetentionDays)
    @State private var offlineAudioDays      = PreferencesStore.shared.offlineAudioDays
    @State private var offlineAudioCustom    = ![nil, 0, 7].contains(PreferencesStore.shared.offlineAudioDays)
    @AppStorage("merlin_developer_mode") private var developerMode: Bool = false
    /// Löschfrist (serverseitig, siehe RetentionStore); 0 = keine eigene Frist.
    @State private var retentionDays          = 0
    @State private var retentionFavoritesDays = 0
    @State private var retentionError: String? = nil
    @State private var retentionSaveTask: Task<Void, Never>? = nil
    @State private var isTesting              = false
    @State private var showClearCacheConfirm  = false
    @State private var showLogoutConfirm      = false
    @State private var cacheCleared           = false
    @State private var testResult: TestResult? = nil
    @State private var serverStorageUsage: MerlinAPI.StorageUsage? = nil
    @State private var serverStorageError     = false
    @State private var localCacheBytes: Int64? = nil
    @FocusState private var focusedField: Field?

    @StateObject private var loginFlow   = LoginFlowService()
    @State private var isPolling         = false
    @State private var loginFlowError: String? = nil
    @State private var showLoginSuccess  = false
    @State private var keychainDebugInfo: String? = nil
    @State private var pollTask: Task<Void, Never>? = nil
    @State private var safariLoginURL: IdentifiableURL? = nil
    @State private var showSiteCredentials = false

    enum Field { case url, username, password }
    enum TestResult { case success(String), failure(String) }

    var body: some View {
        NavigationStack {
            Form {
                // MARK: - Login Flow
                Section {
                    Picker("Backend", selection: $backendKind) {
                        Text("Nextcloud").tag(CredentialsStore.BackendKind.nextcloud)
                        Text(L("settings.account.backendStandalone")).tag(CredentialsStore.BackendKind.standalone)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: backendKind) { _, newValue in
                        CredentialsStore.shared.backendKind = newValue
                    }

                    LabeledContent(L("settings.account.urlLabel")) {
                        TextField(L("settings.account.urlPlaceholder"), text: $nextcloudUrl)
                            .keyboardType(.URL)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .multilineTextAlignment(.trailing)
                            .focused($focusedField, equals: .url)
                            .onSubmit { saveURL() }
                    }

                    Button {
                        saveURL()
                        startLoginFlow()
                    } label: {
                        HStack {
                            Label(backendKind == .standalone
                                    ? L("settings.account.loginButtonStandalone")
                                    : L("settings.account.loginButton"),
                                  systemImage: "arrow.right.circle")
                            Spacer()
                            if loginFlow.isLoading {
                                ProgressView().progressViewStyle(.circular)
                            }
                        }
                    }
                    .disabled(nextcloudUrl.isEmpty || nextcloudUrl == "https://" || loginFlow.isLoading || isPolling)

                    if isPolling {
                        HStack(spacing: 8) {
                            ProgressView().progressViewStyle(.circular)
                            Text(L("settings.account.waitingForBrowser"))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button(L("common.cancel"), role: .cancel) { cancelLoginFlow() }
                                .font(.footnote)
                        }
                    }

                    if showLoginSuccess {
                        Label(L("settings.account.loggedInSuccess"), systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .font(.footnote)
                    }

                    if CredentialsStore.shared.isConfigured {
                        Button(role: .destructive) {
                            showLogoutConfirm = true
                        } label: {
                            Label(L("common.logout"), systemImage: "rectangle.portrait.and.arrow.right")
                        }
                        .confirmationDialog(
                            L("settings.account.logoutDialogTitle"),
                            isPresented: $showLogoutConfirm,
                            titleVisibility: .visible
                        ) {
                            Button(L("common.logout"), role: .destructive) { logout() }
                            Button(L("common.cancel"), role: .cancel) {}
                        } message: {
                            Text(L("settings.account.logoutDialogMessage"))
                        }
                    }

                    if developerMode, let info = keychainDebugInfo {
                        Text(info)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.primary)
                            .padding(8)
                            .background(Color(.systemFill))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    }

                    if let err = loginFlowError {
                        Label(err, systemImage: "xmark.circle.fill")
                            .foregroundStyle(.red)
                            .font(.footnote)
                    }
                } header: {
                    Text(L("settings.account.sectionHeader"))
                } footer: {
                    Text(L("settings.account.footer"))
                }

                // MARK: - Test Connection
                Section {
                    Button {
                        testConnection()
                    } label: {
                        HStack {
                            Label(L("settings.testConnection.button"), systemImage: "network")
                            Spacer()
                            if isTesting { ProgressView().progressViewStyle(.circular) }
                        }
                    }
                    .disabled(isTesting || !CredentialsStore.shared.isConfigured)

                    if let result = testResult {
                        switch result {
                        case .success(let msg):
                            Label(msg, systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green).font(.footnote)
                        case .failure(let msg):
                            Label(msg, systemImage: "xmark.circle.fill")
                                .foregroundStyle(.red).font(.footnote)
                        }
                    }
                }

                // MARK: - Paywall-Abos
                Section {
                    Button {
                        showSiteCredentials = true
                    } label: {
                        Label(L("settings.paywall.rowTitle"), systemImage: "lock.shield")
                    }
                } footer: {
                    Text(L("settings.paywall.footer"))
                }

                // MARK: - App preferences
                Section {
                    Picker(L("settings.preferences.defaultViewLabel"), selection: $defaultFilter) {
                        // Weiterlesen/Weiterschauen sind dynamische, oft leere
                        // Listen – als Standard-Startansicht ausgeschlossen.
                        // Dateien gibt es nur mit Nextcloud.
                        ForEach(ArticleFilter.allCases.filter {
                            !$0.isContinue && ($0.group != .files || CredentialsStore.shared.supportsNextcloudOnlyFeatures)
                        }) { filter in
                            Label(filter.label, systemImage: filter.systemImage)
                                .tag(filter)
                        }
                    }
                    .onChange(of: defaultFilter) { _, new in
                        PreferencesStore.shared.defaultFilter = new
                        syncPreferences()
                    }
                    Picker(L("settings.preferences.progressBarLabel"), selection: $progressEdge) {
                        ForEach(ProgressEdge.allCases, id: \.self) { edge in
                            Label(edge.label, systemImage: edge.systemImage)
                                .tag(edge)
                        }
                    }
                    .onChange(of: progressEdge) { _, new in
                        PreferencesStore.shared.progressEdge = new
                        syncPreferences()
                    }
                    Toggle(L("settings.preferences.saveProgressLabel"), isOn: $saveProgress)
                        .onChange(of: saveProgress) { _, new in
                            PreferencesStore.shared.saveProgress = new
                            syncPreferences()
                        }
                    Toggle(L("settings.preferences.resumeOnOpenLabel"), isOn: $resumeOnOpen)
                        .onChange(of: resumeOnOpen) { _, new in
                            PreferencesStore.shared.resumeOnOpen = new
                            syncPreferences()
                        }
                } header: {
                    Text(L("settings.preferences.sectionHeader"))
                } footer: {
                    Text(L("settings.preferences.footer"))
                }

                // MARK: - Erinnerungen
                ReminderTimesSection(onChange: syncPreferences)

                // MARK: - Löschfrist
                if RetentionStore.shared.isSupported {
                    Section {
                        RetentionSlider(title: L("settings.retention.articlesLabel"),
                                        maxDays: RetentionStore.shared.maxDays,
                                        days: $retentionDays)
                            .onChange(of: retentionDays) { _, _ in scheduleRetentionSave() }
                        RetentionSlider(title: L("settings.retention.favoritesLabel"),
                                        maxDays: RetentionStore.shared.favoritesMaxDays,
                                        days: $retentionFavoritesDays)
                            .onChange(of: retentionFavoritesDays) { _, _ in scheduleRetentionSave() }
                        if let err = retentionError {
                            Label(err, systemImage: "xmark.circle.fill")
                                .foregroundStyle(.red)
                                .font(.footnote)
                        }
                    } header: {
                        Text(L("settings.retention.sectionHeader"))
                    } footer: {
                        Text(L("settings.retention.footer"))
                    }
                }

                // MARK: - Offline-Audio
                // Erst sichtbar, nachdem beim ersten Download gewählt wurde.
                if offlineAudioDays != nil {
                    Section {
                        Picker(L("settings.offlineAudio.retentionLabel"), selection: Binding(
                            get: { offlineAudioCustom ? -1 : (offlineAudioDays ?? 0) },
                            set: { choice in
                                offlineAudioCustom = choice == -1
                                setOfflineAudioDays(choice == -1 ? 14 : choice)
                            }
                        )) {
                            Text(L("tts.offline.untilArchived")).tag(0)
                            Text(String(format: L("tts.offline.days"), 7)).tag(7)
                            Text(L("tts.offline.custom")).tag(-1)
                        }
                        if offlineAudioCustom {
                            Stepper(
                                String(format: L("tts.offline.days"), offlineAudioDays ?? 14),
                                value: Binding(get: { offlineAudioDays ?? 14 }, set: { setOfflineAudioDays($0) }),
                                in: 1...3650)
                        }
                    } header: {
                        Text(L("settings.offlineAudio.sectionHeader"))
                    }
                }

                // MARK: - Cache
                Section {
                    Toggle(L("settings.cache.wifiOnlyToggle"), isOn: $prefetchWifiOnly)
                        .onChange(of: prefetchWifiOnly) { _, new in
                            PreferencesStore.shared.prefetchImagesOnWifiOnly = new
                        }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L("settings.cache.retentionLabel"))
                        Slider(value: $cacheRetentionDays, in: 0...365, step: 1)
                            .onChange(of: cacheRetentionDays) { _, new in
                                PreferencesStore.shared.cacheRetentionDays = Int(new)
                            }
                        Text(cacheRetentionDays == 0
                             ? L("settings.cache.retentionOff")
                             : String(format: L("settings.cache.retentionDaysFormat"), Int(cacheRetentionDays)))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Button(role: .destructive) {
                        showClearCacheConfirm = true
                    } label: {
                        Label(L("settings.cache.clearButton"), systemImage: "trash")
                    }
                    .confirmationDialog(
                        L("settings.cache.clearDialogTitle"),
                        isPresented: $showClearCacheConfirm,
                        titleVisibility: .visible
                    ) {
                        Button(L("settings.cache.clearDialogConfirm"), role: .destructive) { clearCache() }
                        Button(L("common.cancel"), role: .cancel) {}
                    } message: {
                        Text(L("settings.cache.clearDialogMessage"))
                    }

                    if cacheCleared {
                        Label(L("settings.cache.clearedSuccess"), systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .font(.footnote)
                    }
                } header: {
                    Text(L("settings.cache.sectionHeader"))
                } footer: {
                    Text(L("settings.cache.footer"))
                }

                // MARK: - Storage
                Section {
                    LabeledContent(L("settings.storage.serverLabel")) {
                        if let usage = serverStorageUsage {
                            Text(Self.byteFormatter.string(fromByteCount: Int64(usage.totalBytes)))
                                .foregroundStyle(.secondary)
                        } else if serverStorageError {
                            Text(L("settings.storage.loadError"))
                                .font(.footnote)
                                .foregroundStyle(.red)
                        } else if CredentialsStore.shared.isConfigured {
                            ProgressView().progressViewStyle(.circular)
                        } else {
                            Text("–").foregroundStyle(.secondary)
                        }
                    }
                    LabeledContent(L("settings.storage.localLabel")) {
                        if let bytes = localCacheBytes {
                            Text(Self.byteFormatter.string(fromByteCount: bytes))
                                .foregroundStyle(.secondary)
                        } else {
                            ProgressView().progressViewStyle(.circular)
                        }
                    }
                } header: {
                    Text(L("settings.storage.sectionHeader"))
                } footer: {
                    Text(L("settings.storage.footer"))
                }

                // MARK: - Other Merlin apps
                Section {
                    NavigationLink {
                        MerlinAppsView()
                    } label: {
                        Label(L("settings.apps.title"), systemImage: "laptopcomputer.and.iphone")
                    }
                }

                // MARK: - About
                Section {
                    HStack {
                        Text(L("settings.about.versionLabel"))
                        Spacer()
                        Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text(L("settings.about.commitLabel"))
                        Spacer()
                        Text(BuildInfo.commit)
                            .font(.system(.body, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    if let privacyURL = URL(string: "https://github.com/Dexxes/merlin-ios/blob/main/PRIVACY.md") {
                        Link(destination: privacyURL) {
                            Label(L("settings.about.privacyLabel"), systemImage: "hand.raised")
                        }
                    }
                    // Öffnet die Mail-App mit vorbelegtem Empfänger und Betreff.
                    if let contactURL = URL(string: "mailto:jvb@live.de?subject=Merlin%2FiOS%3A%20") {
                        Link(destination: contactURL) {
                            Label(L("settings.about.contactDeveloperLabel"), systemImage: "envelope")
                        }
                    }
                    if let repoURL = URL(string: "https://github.com/dexxes/merlin-ios") {
                        Link(destination: repoURL) {
                            Label(L("settings.about.sourceCodeLabel"), systemImage: "chevron.left.forwardslash.chevron.right")
                        }
                    }
                } header: {
                    Text(L("settings.about.sectionHeader"))
                }

                // MARK: - Developer
                Section {
                    Toggle(isOn: $developerMode) {
                        Label(L("settings.developer.modeToggle"), systemImage: "hammer")
                    }
                    if developerMode {
                        CredentialDebugView()
                    }
                } header: {
                    Text(L("settings.developer.sectionHeader"))
                }
            }
            .navigationTitle(L("common.settings"))
            .navigationBarTitleDisplayMode(.inline)
            // Am Form, nicht an der Section: Ein Modifier an einer Section gilt für
            // jede ihrer Zeilen (Knopf und Fußzeile). Zwei Sheets an derselben
            // Bindung schließen sich beim ersten Öffnen gleich wieder.
            .sheet(isPresented: $showSiteCredentials) {
                SiteCredentialsView()
            }
            // fullScreenCover statt sheet — nested sheets auf iOS können
            // dazu führen dass beim Schließen des inneren Sheets der äußere
            // mitgeschlossen wird.
            .fullScreenCover(item: $safariLoginURL) { item in
                // Eigene Leiste mit "Abbrechen": Ohne sie verdeckt das
                // Vollbild den Abbrechen-Knopf darunter, und wer den Login
                // nicht abschließt, käme nicht mehr zurück.
                NavigationStack {
                    SafariLoginView(url: item.url)
                        .ignoresSafeArea(edges: .bottom)
                        .navigationTitle(L("common.login"))
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button(L("common.cancel")) { cancelLoginFlow() }
                            }
                        }
                }
            }
            .task { await loadStorageUsage() }
            .task {
                syncRetentionState()
                await RetentionStore.shared.refresh()
                syncRetentionState()
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("common.done")) { dismiss() }
                }
            }
        }
    }

    // MARK: - Login Flow

    // MARK: - Auto-save helpers

    private func saveURL() {
        CredentialsStore.shared.nextcloudUrl = nextcloudUrl
    }

    private func syncPreferences() {
        Task {
            do {
                try await MerlinAPI.shared.updateSettings(PreferencesStore.shared.toServerDict())
            } catch {
                if case MerlinAPIError.networkError = error {
                    // Offline — SettingsSyncQueue retries with the latest
                    // local state once connectivity returns, so the change
                    // isn't silently lost for other devices.
                    SettingsSyncQueue.shared.markDirty()
                }
            }
        }
    }

    // MARK: - Löschfrist

    private func syncRetentionState() {
        retentionDays          = RetentionStore.shared.userDays
        retentionFavoritesDays = RetentionStore.shared.favoritesUserDays
    }

    /// Speichert direkt (nicht über SettingsSyncQueue, siehe RetentionStore),
    /// kurz verzögert, falls beide Slider direkt nacheinander bewegt werden.
    /// Bei einem Fehler springt der Slider auf den Serverstand zurück.
    private func scheduleRetentionSave() {
        retentionSaveTask?.cancel()
        retentionSaveTask = Task {
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled else { return }
            let store = RetentionStore.shared
            let days          = retentionDays == store.userDays ? nil : retentionDays
            let favoritesDays = retentionFavoritesDays == store.favoritesUserDays ? nil : retentionFavoritesDays
            guard days != nil || favoritesDays != nil else { return }
            retentionError = nil
            do {
                try await store.save(days: days, favoritesDays: favoritesDays)
            } catch {
                retentionError = L("settings.retention.saveFailed")
                syncRetentionState()
            }
        }
    }

    // MARK: - Login Flow

    private func startLoginFlow() {
        loginFlowError   = nil
        showLoginSuccess = false

        let serverUrl = nextcloudUrl
        pollTask = Task {
            do {
                let loginUrl = try await loginFlow.start(serverUrl: serverUrl)
                safariLoginURL = IdentifiableURL(url: loginUrl)

                isPolling = true
                try await loginFlow.pollForCredentials()
                // Credentials are now in CredentialsStore — update local state for display
                nextcloudUrl = CredentialsStore.shared.nextcloudUrl
                username     = CredentialsStore.shared.username
                appPassword  = CredentialsStore.shared.appPassword
                isPolling    = false
                safariLoginURL = nil

                // Pull preferences from server and update local state
                if let serverSettings = try? await MerlinAPI.shared.getSettings() {
                    PreferencesStore.shared.loadFromServer(serverSettings)
                    await GeniosLibraryStore.shared.refresh()
                    defaultFilter    = PreferencesStore.shared.defaultFilter
                    progressEdge     = PreferencesStore.shared.progressEdge
                    saveProgress     = PreferencesStore.shared.saveProgress
                    resumeOnOpen     = PreferencesStore.shared.resumeOnOpen
                    prefetchWifiOnly = PreferencesStore.shared.prefetchImagesOnWifiOnly
                    RetentionStore.shared.apply(serverSettings)
                    syncRetentionState()
                }

                // Debug: direkt nach dem Speichern prüfen ob Keychain lesbar ist
                let urlStatus  = CredentialsStore.shared.debugWriteTest()
                let store      = CredentialsStore.shared
                keychainDebugInfo = """
                    write-test: \(urlStatus)
                    url:  \(!store.nextcloudUrl.isEmpty  ? "✓ \(store.nextcloudUrl)" : "✗ leer")
                    user: \(!store.username.isEmpty      ? "✓ \(store.username)"     : "✗ leer")
                    pass: \(!store.appPassword.isEmpty   ? "✓ gesetzt"               : "✗ leer")
                    isConfigured: \(store.isConfigured   ? "✓" : "✗")
                    """

                showLoginSuccess = true
                onLoginSuccess?()
            } catch is CancellationError {
                isPolling = false
            } catch {
                isPolling      = false
                loginFlowError = error.localizedDescription
            }
        }
    }

    private func cancelLoginFlow() {
        pollTask?.cancel()
        pollTask       = nil
        isPolling      = false
        safariLoginURL = nil
        loginFlow.cancel()
    }

    private func logout() {
        cancelLoginFlow()
        CredentialsStore.shared.clearCredentials()
        // Browser-Session löschen damit beim nächsten Login ein anderer
        // Nextcloud-User gewählt werden kann (kein Cookie-/Session-Carry-over).
        WKWebsiteDataStore.default().removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
            modifiedSince: .distantPast
        ) {}
        URLCache.shared.removeAllCachedResponses()
        nextcloudUrl = "https://"
        username     = ""
        appPassword  = ""
        showLoginSuccess = false
        keychainDebugInfo = nil
        testResult = nil
        serverStorageUsage = nil
        serverStorageError = false
        // Gespeicherte Artikel, Bilder, PDFs, Markierungen, Lesepositionen und
        // offene Änderungen gehören zum bisherigen Konto: nach dem Abmelden
        // sollen sie weder lesbar bleiben noch beim nächsten Login gegen ein
        // anderes Konto abgespielt werden.
        Task {
            await Self.wipeLocalAccountData()
            await loadStorageUsage()
        }
    }

    /// Löscht alles, was lokal zum angemeldeten Konto gehört (beim Abmelden).
    private static func wipeLocalAccountData() async {
        OfflineMutationQueue.shared.removeAll()
        OfflineHighlightQueue.shared.removeAll()
        ProgressSyncQueue.shared.removeAll()
        ProgressSyncQueue.media.removeAll()
        SettingsSyncQueue.shared.reset()
        await ReminderService.shared.removeAll()
        await clearLocalContent()
    }

    /// Alles Zwischengespeicherte; offene Änderungen und Erinnerungen bleiben.
    private static func clearLocalContent() async {
        PreferencesStore.shared.clearReadingPositions()
        PreferencesStore.shared.clearCachedListMeta()
        await ArticleCacheService.shared.clear()
        await ImageCacheService.shared.clear()
        await PDFCacheService.shared.clear()
        await HighlightCacheService.shared.clear()
    }

    private func setOfflineAudioDays(_ days: Int) {
        offlineAudioDays = days
        PreferencesStore.shared.offlineAudioDays = days
        OfflineAudioStore.shared.purgeExpired()
    }

    /// Leert den Zwischenspeicher. Die Anmeldung bleibt.
    private func clearCache() {
        URLCache.shared.removeAllCachedResponses()
        WKWebsiteDataStore.default().removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
            modifiedSince: .distantPast
        ) {}
        cacheCleared = false
        Task {
            await Self.clearLocalContent()
            cacheCleared = true
            await loadStorageUsage()
        }
    }

    // MARK: - Storage

    private static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    private func loadStorageUsage() async {
        // Verzeichnis-Enumeration ist blockierendes IO — vom Main-Actor weg,
        // damit die Form beim Öffnen der Settings nicht ruckelt.
        localCacheBytes = await Task.detached(priority: .utility) {
            LocalStorageService.totalCacheBytes()
        }.value

        guard CredentialsStore.shared.isConfigured else { return }
        do {
            serverStorageUsage = try await MerlinAPI.shared.getStorageUsage()
            serverStorageError = false
        } catch {
            serverStorageError = true
        }
    }

    private func testConnection() {
        isTesting  = true
        testResult = nil
        Task {
            do {
                try await MerlinAPI.shared.testConnection()
                testResult = .success("Connection successful!")
            } catch {
                testResult = .failure(error.localizedDescription)
            }
            isTesting = false
        }
    }

    // MARK: - Helpers

    /// Wraps URL to satisfy `Identifiable` for `.sheet(item:)`.
    private struct IdentifiableURL: Identifiable {
        let id = UUID()
        let url: URL
    }
}

// MARK: - Löschfrist-Slider

/// Slider für eine Löschfrist, tageweise wie der Zwischenspeicher-Slider.
/// Ganz rechts steht „so lange wie erlaubt“ (gespeichert als 0): „Maximum
/// (N Tage)“ bei Admin-Vorgabe, sonst „Nie löschen“. 0 statt N, damit eine
/// spätere Änderung der Admin-Vorgabe weiter gilt. Ohne Vorgabe reicht der
/// Slider bis `RetentionStore.sliderDaysWithoutMax` (bzw. bis zu einem
/// anderswo gespeicherten größeren Wert). `days` ändert sich erst beim
/// Loslassen, damit nicht jeder Zwischenwert gespeichert wird.
private struct RetentionSlider: View {
    let title: String
    /// Admin-Maximum, 0 = keine Vorgabe.
    let maxDays: Int
    /// Nutzerwahl, 0 = keine eigene Frist.
    @Binding var days: Int

    @State private var value: Double = 1

    /// Rechter Anschlag des Sliders, steht für 0.
    private var end: Int {
        maxDays > 0 ? maxDays : max(RetentionStore.sliderDaysWithoutMax, days) + 1
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
            if end > 1 {
                Slider(value: $value, in: 1...Double(end), step: 1) { editing in
                    if !editing { days = toDays(value) }
                }
            }
            Text(label(toDays(value)))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .onAppear { value = toValue(days) }
        .onChange(of: days) { _, new in value = toValue(new) }
        .onChange(of: maxDays) { _, _ in value = toValue(days) }
    }

    private func toValue(_ d: Int) -> Double {
        Double(d == 0 ? end : min(d, end))
    }

    private func toDays(_ v: Double) -> Int {
        let d = Int(v.rounded())
        return d >= end ? 0 : d
    }

    private func label(_ d: Int) -> String {
        if d == 0 {
            return maxDays > 0
                ? String(format: L("settings.retention.maximum"), maxDays)
                : L("settings.retention.never")
        }
        return String(format: L("settings.retention.afterDays"), d)
    }
}

// MARK: - Credential Debug View

private struct CredentialDebugView: View {
    private let store = CredentialsStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Keychain Store", systemImage: "key.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.bottom, 2)

            row("kc.url",      value: store.nextcloudUrl.isEmpty  ? "<nil>" : store.nextcloudUrl)
            row("kc.user",     value: store.username.isEmpty      ? "<nil>" : store.username)
            row("kc.pass",     value: store.appPassword.isEmpty   ? "<nil>" : "<gesetzt>")

            Divider()

            row("isConfigured", value: store.isConfigured ? "✓ true" : "✗ false")

            Divider()

            // Gleiche Ausgabe wie in der Share-Extension (Logo lange drücken):
            // Bundle-ID, App-Groups aus dem Profil, Keychain-Gruppen.
            Text(store.keychainDiagnostics)
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
        }
        .font(.system(size: 12, design: .monospaced))
        .padding(10)
        .background(Color(.systemFill))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func row(_ key: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 4) {
            Text(key)
                .foregroundStyle(.secondary)
                .frame(width: 110, alignment: .leading)
            Text(value)
                .foregroundStyle(.primary)
                .lineLimit(2)
                .truncationMode(.middle)
        }
    }
}

// MARK: - Ephemeral WKWebView login wrapper

/// Zeigt die Nextcloud-Login-Seite in einem WKWebView mit nicht-persistentem
/// DataStore (nonPersistent). Dadurch gibt es keine geteilten Cookies mit Safari
/// und jeder Login-Versuch startet mit einer frischen Session — kein
/// "falscher User" durch einen alten Cookie.
private struct SafariLoginView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = WKWebsiteDataStore.nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
