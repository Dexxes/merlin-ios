import SwiftUI
import WebKit
#if canImport(MerlinShared)
import MerlinShared
#endif

// Unterseiten der Einstellungen (Übersicht: `SettingsView.swift`).

enum SettingsPage: Hashable {
    case account, reading, library, reminders, offline, about

    var title: String {
        switch self {
        case .account:   return L("settings.account.sectionHeader")
        case .reading:   return L("settings.ios.reading")
        case .library:   return L("settings.ios.library")
        case .reminders: return L("reminders.settings.title")
        case .offline:   return L("settings.ios.offline")
        case .about:     return L("settings.about.sectionHeader")
        }
    }

    var systemImage: String {
        switch self {
        case .account:   return "person"
        case .reading:   return "textformat.size"
        case .library:   return "books.vertical"
        case .reminders: return "bell"
        case .offline:   return "arrow.down.circle"
        case .about:     return "info"
        }
    }

    var color: Color {
        switch self {
        case .account:   return .blue
        case .reading:   return .blue
        case .library:   return .orange
        case .reminders: return .red
        case .offline:   return .indigo
        case .about:     return .gray
        }
    }
}

/// Zeile der Übersicht: Symbol, Titel und darunter der aktuelle Stand.
struct SettingsRow: View {
    let title: String
    let summary: String?
    let systemImage: String
    let color: Color

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(color, in: RoundedRectangle(cornerRadius: 7))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let summary, !summary.isEmpty {
                    Text(summary)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Der Stand, den die Übersicht unter den Zeilen zeigt.
@MainActor
struct SettingsSummary {
    var username = ""
    var server = ""
    var reading = ""
    var library = ""
    var reminders = ""

    static func current() -> SettingsSummary {
        let prefs = PreferencesStore.shared
        let credentials = CredentialsStore.shared

        let font = prefs.readerCustomFontFamily ?? prefs.readerFont.label
        let filter = prefs.defaultFilter
        var library = [String(format: L("settings.ios.startSummary"),
                              "\(filter.group.settingsLabel) · \(filter.label)")]
        let retention = RetentionStore.shared
        if retention.isSupported {
            library.append(String(format: L("settings.ios.retentionSummary"),
                                  retentionText(retention.userDays, max: retention.maxDays)))
        }
        let times = prefs.reminderTimes
        var server = credentials.nextcloudUrl
        if server.hasPrefix("https://") { server.removeFirst("https://".count) }

        return SettingsSummary(
            username: credentials.username,
            server: server,
            reading: "\(prefs.readerTheme.label) · \(font) · \(prefs.readerFontSize)",
            library: library.joined(separator: "\n"),
            reminders: [times.evening, times.morning, times.weekend, times.nextWeek].joined(separator: " · ")
        )
    }

    /// `0` = so lange wie erlaubt: „Maximum (N Tage)“ bei Admin-Vorgabe, sonst „Nie löschen“.
    static func retentionText(_ days: Int, max maxDays: Int) -> String {
        if days != 0 && (maxDays == 0 || days < maxDays) {
            return String(format: L("settings.retention.afterDays"), days)
        }
        return maxDays > 0
            ? String(format: L("settings.retention.maximum"), maxDays)
            : L("settings.retention.never")
    }

    static func bytes(_ count: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
    }
}

private extension ContentGroup {
    var settingsLabel: String {
        switch self {
        case .pages:  return L("navigationMenu.tab.text")
        case .videos: return L("navigationMenu.tab.video")
        case .audio:  return L("navigationMenu.tab.audio")
        case .files:  return L("navigationMenu.tab.files")
        }
    }
}

// MARK: - Server-Sync

@MainActor
enum SettingsSync {
    static func push() {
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
}

// MARK: - Lokale Daten

@MainActor
enum LocalAccountData {
    /// Web-Cache und Browser-Session des Readers und der Anmeldung.
    static func clearWebData() {
        URLCache.shared.removeAllCachedResponses()
        WKWebsiteDataStore.default().removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
            modifiedSince: .distantPast
        ) {}
    }

    /// Löscht alles, was lokal zum angemeldeten Konto gehört (beim Abmelden).
    static func wipe() async {
        OfflineMutationQueue.shared.removeAll()
        OfflineHighlightQueue.shared.removeAll()
        ProgressSyncQueue.shared.removeAll()
        ProgressSyncQueue.media.removeAll()
        SettingsSyncQueue.shared.reset()
        GeniosLibraryStore.shared.reset()
        if let defaults = PendingShare.sharedDefaults {
            PendingShare.removeAll(from: defaults)
        }
        await ReminderService.shared.removeAll()
        await clearContent()
    }

    /// Alles Zwischengespeicherte; offene Änderungen und Erinnerungen bleiben.
    static func clearContent() async {
        PreferencesStore.shared.clearReadingPositions()
        PreferencesStore.shared.clearCachedListMeta()
        await ArticleCacheService.shared.clear()
        await ImageCacheService.shared.clear()
        await PDFCacheService.shared.clear()
        await HighlightCacheService.shared.clear()
    }
}

// MARK: - Konto

struct AccountSettingsPage: View {
    let onLogout: () -> Void

    @State private var isTesting = false
    @State private var testResult: TestResult? = nil
    @State private var showLogoutConfirm = false

    private enum TestResult { case success, failure(String) }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(String(format: L("settings.ios.loggedInAs"), CredentialsStore.shared.username))
                    Text(CredentialsStore.shared.nextcloudUrl)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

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
                .disabled(isTesting)

                if let result = testResult {
                    switch result {
                    case .success:
                        Label(L("settings.ios.testSuccess"), systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green).font(.footnote)
                    case .failure(let msg):
                        Label(msg, systemImage: "xmark.circle.fill")
                            .foregroundStyle(.red).font(.footnote)
                    }
                }
            }

            Section {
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
                    Button(L("common.logout"), role: .destructive) { onLogout() }
                    Button(L("common.cancel"), role: .cancel) {}
                } message: {
                    Text(L("settings.account.logoutDialogMessage"))
                }
            }
        }
    }

    private func testConnection() {
        isTesting  = true
        testResult = nil
        Task {
            do {
                try await MerlinAPI.shared.testConnection()
                testResult = .success
            } catch {
                testResult = .failure(error.localizedDescription)
            }
            isTesting = false
        }
    }
}

// MARK: - Lesen

/// Dieselben Werte wie das Darstellungsblatt im Reader, plus Lesefortschritt.
struct ReadingSettingsPage: View {
    @State private var theme        = PreferencesStore.shared.readerTheme
    @State private var readerFont   = PreferencesStore.shared.readerFont
    @State private var customFont   = PreferencesStore.shared.readerCustomFontFamily
    @State private var fontSize     = PreferencesStore.shared.readerFontSize
    @State private var lineHeight   = PreferencesStore.shared.lineHeight
    @State private var paperTexture = PreferencesStore.shared.readerPaperTexture
    @State private var quoteMode    = PreferencesStore.shared.readerQuoteMode
    @State private var progressEdge = PreferencesStore.shared.progressEdge
    @State private var saveProgress = PreferencesStore.shared.saveProgress
    @State private var resumeOnOpen = PreferencesStore.shared.resumeOnOpen
    @State private var showFontPicker = false
    @AppStorage("merlin_accent_progress_color") private var accentColorHex: String = "#FF3B30"

    private let fontSizes = [13, 15, 17, 19, 21, 24]

    var body: some View {
        Form {
            appearanceSection
            progressSection
        }
        .sheet(isPresented: $showFontPicker) {
            InstalledFontPickerView(selection: Binding(
                get: { customFont },
                set: { new in
                    customFont = new
                    PreferencesStore.shared.readerCustomFontFamily = new
                }
            ))
        }
    }

    // Die Bindungen stehen einzeln, damit der Type-Checker die Section schafft.

    private var themeBinding: Binding<ReaderTheme> {
        Binding(
            get: { theme },
            set: { theme = $0; PreferencesStore.shared.readerTheme = $0; SettingsSync.push() }
        )
    }

    /// Keine Voreinstellung markiert, solange eine installierte Schrift gilt.
    private var fontBinding: Binding<ReaderFont?> {
        Binding(
            get: { customFont == nil ? readerFont : nil },
            set: { new in
                guard let new else { return }
                readerFont = new
                customFont = nil
                PreferencesStore.shared.readerFont = new
                PreferencesStore.shared.readerCustomFontFamily = nil
                SettingsSync.push()
            }
        )
    }

    private var fontSizeBinding: Binding<Int> {
        Binding(
            get: { fontSize },
            set: { fontSize = $0; PreferencesStore.shared.readerFontSize = $0; SettingsSync.push() }
        )
    }

    private var lineHeightBinding: Binding<Double> {
        Binding(
            get: { lineHeight },
            set: { new in
                lineHeight = (new * 10).rounded() / 10
                PreferencesStore.shared.lineHeight = lineHeight
                SettingsSync.push()
            }
        )
    }

    private var appearanceSection: some View {
        Section {
            segmented(L("articleReader.appearance.theme"), selection: themeBinding,
                      values: ReaderTheme.allCases) { $0.label }
            segmented(L("articleReader.appearance.font"), selection: fontBinding,
                      values: ReaderFont.allCases.map { Optional($0) }) { $0?.label ?? "" }

            Button {
                showFontPicker = true
            } label: {
                LabeledContent(L("articleReader.appearance.installedFont")) {
                    Text(customFont ?? L("articleReader.appearance.installedFontNone"))
                }
            }
            .foregroundStyle(.primary)

            segmented(L("articleReader.appearance.fontSize"), selection: fontSizeBinding,
                      values: fontSizes) { "\($0)" }

            Stepper(value: lineHeightBinding, in: 1.2...2.0, step: 0.1) {
                LabeledContent(L("articleReader.appearance.lineSpacing")) {
                    Text(lineHeight, format: .number.precision(.fractionLength(1)))
                }
            }

            // Wirkt nur in Hell/Sepia, daher im Dunkel-Theme ausgegraut.
            Toggle(L("articleReader.appearance.paperTexture"), isOn: $paperTexture)
                .disabled(theme == .dark)
                .onChange(of: paperTexture) { _, new in
                    PreferencesStore.shared.readerPaperTexture = new
                }
            Toggle(L("articleReader.appearance.quoteMode"), isOn: $quoteMode)
                .onChange(of: quoteMode) { _, new in
                    PreferencesStore.shared.readerQuoteMode = new
                }
        } header: {
            Text(L("settings.ios.display"))
        } footer: {
            Text(L("articleReader.appearance.quoteModeFooter"))
        }
    }

    private var progressSection: some View {
        Section {
            Picker(L("settings.preferences.progressBarLabel"), selection: $progressEdge) {
                ForEach(ProgressEdge.allCases, id: \.self) { edge in
                    Label(edge.label, systemImage: edge.systemImage)
                        .tag(edge)
                }
            }
            .onChange(of: progressEdge) { _, new in
                PreferencesStore.shared.progressEdge = new
                SettingsSync.push()
            }
            ColorPicker(L("articleReader.appearance.accentColor"), selection: Binding(
                get: { Color(hexString: accentColorHex) ?? .red },
                set: { accentColorHex = $0.hexString }
            ), supportsOpacity: false)
                .onChange(of: accentColorHex) { _, new in
                    PreferencesStore.shared.accentProgressColorHex = new
                    SettingsSync.push()
                }
            Toggle(L("settings.preferences.saveProgressLabel"), isOn: $saveProgress)
                .onChange(of: saveProgress) { _, new in
                    PreferencesStore.shared.saveProgress = new
                    SettingsSync.push()
                }
            Toggle(L("settings.preferences.resumeOnOpenLabel"), isOn: $resumeOnOpen)
                .onChange(of: resumeOnOpen) { _, new in
                    PreferencesStore.shared.resumeOnOpen = new
                    SettingsSync.push()
                }
        } header: {
            Text(L("settings.ios.readingProgress"))
        } footer: {
            Text(L("settings.ios.readingFooter"))
        }
    }

    private func segmented<Value: Hashable>(_ title: String, selection: Binding<Value>, values: [Value],
                                            label: @escaping (Value) -> String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
            Picker(title, selection: selection) {
                ForEach(values, id: \.self) { Text(label($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }
}

// MARK: - Bibliothek

struct LibrarySettingsPage: View {
    @State private var defaultFilter = PreferencesStore.shared.defaultFilter

    /// Weiterlesen/Weiterschauen sind dynamische, oft leere Listen – als
    /// Standard-Startansicht ausgeschlossen. Dateien gibt es nur mit Nextcloud.
    private var filters: [ArticleFilter] {
        ArticleFilter.allCases.filter {
            !$0.isContinue && ($0.group != .files || CredentialsStore.shared.supportsNextcloudOnlyFeatures)
        }
    }

    var body: some View {
        Form {
            Section {
                Picker(L("settings.preferences.defaultViewLabel"), selection: $defaultFilter) {
                    ForEach(filters) { filter in
                        Label("\(filter.group.settingsLabel) · \(filter.label)", systemImage: filter.systemImage)
                            .tag(filter)
                    }
                }
                .pickerStyle(.navigationLink)
                .onChange(of: defaultFilter) { _, new in
                    PreferencesStore.shared.defaultFilter = new
                    SettingsSync.push()
                }
            } footer: {
                Text(L("settings.preferences.footer"))
            }

            if RetentionStore.shared.isSupported {
                RetentionSection()
            }
        }
        .task { await RetentionStore.shared.refresh() }
    }
}

// MARK: - Löschfrist

/// Die beiden Löschfristen, in den Einstellungen und beim Einrichten.
struct RetentionSection: View {
    /// Löschfrist (serverseitig, siehe RetentionStore); 0 = keine eigene Frist.
    @State private var retentionDays          = 0
    @State private var retentionFavoritesDays = 0
    @State private var retentionError: String? = nil
    @State private var retentionSaveTask: Task<Void, Never>? = nil

    var body: some View {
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
        // Auch wenn die Werte erst nach dem Öffnen vom Server kommen.
        .onChange(of: RetentionStore.shared.userDays, initial: true) { _, new in retentionDays = new }
        .onChange(of: RetentionStore.shared.favoritesUserDays, initial: true) { _, new in retentionFavoritesDays = new }
    }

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

// MARK: - Offline & Speicher

struct OfflineSettingsPage: View {
    @State private var prefetchWifiOnly = PreferencesStore.shared.prefetchImagesOnWifiOnly
    /// Slider braucht Double; Persistenz erfolgt als Int (siehe PreferencesStore.cacheRetentionDays).
    @State private var cacheRetentionDays = Double(PreferencesStore.shared.cacheRetentionDays)
    @State private var offlineAudioDays   = PreferencesStore.shared.offlineAudioDays
    @State private var offlineAudioCustom = ![nil, 0, 7].contains(PreferencesStore.shared.offlineAudioDays)
    @State private var showClearCacheConfirm = false
    @State private var cacheCleared = false
    @State private var serverStorageUsage: MerlinAPI.StorageUsage? = nil
    @State private var serverStorageError = false
    @State private var localCacheBytes: Int64? = nil

    var body: some View {
        Form {
            storageSection
            downloadSection
            // Erst sichtbar, nachdem beim ersten Download gewählt wurde.
            if offlineAudioDays != nil { offlineAudioSection }
            clearSection
        }
        .task { await loadStorageUsage() }
    }

    private var storageSection: some View {
        Section {
            LabeledContent(L("settings.storage.serverLabel")) {
                if let usage = serverStorageUsage {
                    Text(SettingsSummary.bytes(Int64(usage.totalBytes)))
                        .foregroundStyle(.secondary)
                } else if serverStorageError {
                    Text(L("settings.storage.loadError"))
                        .font(.footnote)
                        .foregroundStyle(.red)
                } else {
                    ProgressView().progressViewStyle(.circular)
                }
            }
            LabeledContent(L("settings.storage.localLabel")) {
                if let bytes = localCacheBytes {
                    Text(SettingsSummary.bytes(bytes))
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
    }

    private var downloadSection: some View {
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
        } header: {
            Text(L("settings.ios.downloads"))
        }
    }

    private var offlineAudioSection: some View {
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

    private var clearSection: some View {
        Section {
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
        } footer: {
            Text(L("settings.cache.footer"))
        }
    }

    private func setOfflineAudioDays(_ days: Int) {
        offlineAudioDays = days
        PreferencesStore.shared.offlineAudioDays = days
        OfflineAudioStore.shared.purgeExpired()
    }

    /// Leert den Zwischenspeicher. Die Anmeldung bleibt.
    private func clearCache() {
        LocalAccountData.clearWebData()
        cacheCleared = false
        Task {
            await LocalAccountData.clearContent()
            cacheCleared = true
            await loadStorageUsage()
        }
    }

    private func loadStorageUsage() async {
        // Verzeichnis-Enumeration ist blockierendes IO — vom Main-Actor weg,
        // damit die Form beim Öffnen nicht ruckelt.
        localCacheBytes = await Task.detached(priority: .utility) {
            LocalStorageService.totalCacheBytes()
        }.value

        do {
            serverStorageUsage = try await MerlinAPI.shared.getStorageUsage()
            serverStorageError = false
        } catch {
            serverStorageError = true
        }
    }
}

// MARK: - Über

struct AboutSettingsPage: View {
    @AppStorage("merlin_developer_mode") private var developerMode: Bool = false

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    var body: some View {
        Form {
            Section {
                LabeledContent(L("settings.about.versionLabel"), value: Self.version)
                LabeledContent(L("settings.about.commitLabel")) {
                    Text(BuildInfo.commit)
                        .font(.system(.body, design: .monospaced))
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
            }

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
            Text("write-test: \(store.debugWriteTest())")
                .font(.system(size: 11, design: .monospaced))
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
