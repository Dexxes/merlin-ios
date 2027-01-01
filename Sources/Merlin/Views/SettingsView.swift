import SwiftUI
import WebKit

/// Einstellungen als kurze Übersicht mit Unterseiten (`SettingsPages.swift`),
/// wie `SettingsScreen.kt` unter Android. Ohne Anmeldung zeigt die Übersicht
/// nur das Anmeldeformular und „Über Merlin“.
struct SettingsView: View {
    // Callback wird nach erfolgreichem Login aufgerufen, nachdem dismiss() schon
    // ausgelöst wurde — für optionale Nachbereitung im aufrufenden View.
    var onLoginSuccess: (() -> Void)? = nil


    @Environment(\.dismiss) private var dismiss

    @State private var path: [SettingsPage] = []
    @State private var isConfigured = CredentialsStore.shared.isConfigured
    @State private var nextcloudUrl = CredentialsStore.shared.nextcloudUrl.isEmpty
                                        ? "https://"
                                        : CredentialsStore.shared.nextcloudUrl
    /// Wird bei jedem Anzeigen der Übersicht neu gelesen (`refreshSummary`).
    @State private var summary = SettingsSummary()
    @State private var serverBytes: Int64? = nil
    @State private var localBytes: Int64? = nil

    @StateObject private var loginFlow   = LoginFlowService()
    @State private var isPolling         = false
    @State private var loginFlowError: String? = nil
    @State private var showLoginSuccess  = false
    @State private var pollTask: Task<Void, Never>? = nil
    @State private var safariLoginURL: IdentifiableURL? = nil
    @State private var showSiteCredentials = false

    var body: some View {
        NavigationStack(path: $path) {
            Form {
                if isConfigured {
                    overviewSections
                } else {
                    loginSection
                    Section { aboutLink }
                }
            }
            .navigationTitle(L("common.settings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { doneButton }
            .navigationDestination(for: SettingsPage.self) { page in
                destination(page)
                    .navigationTitle(page.title)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { doneButton }
            }
            .onAppear { refreshSummary() }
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
            .task(id: isConfigured) { await loadOverviewData() }
        }
    }

    private var doneButton: some ToolbarContent {
        // `dismiss` der Übersicht: schließt auch von einer Unterseite aus das ganze Blatt.
        ToolbarItem(placement: .confirmationAction) {
            Button(L("common.done")) { dismiss() }
        }
    }

    // MARK: - Übersicht

    @ViewBuilder
    private var overviewSections: some View {
        Section {
            NavigationLink(value: SettingsPage.account) {
                HStack(spacing: 12) {
                    Text(summary.username.prefix(1).uppercased())
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(Color.accentColor, in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(summary.username)
                        Text(summary.server)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if showLoginSuccess {
                Label(L("settings.account.loggedInSuccess"), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.footnote)
            }
        }

        Section {
            pageRow(.reading, summary.reading)
            pageRow(.library, summary.library)
            pageRow(.reminders, summary.reminders)
        }

        Section {
            Button {
                showSiteCredentials = true
            } label: {
                SettingsRow(title: L("settings.paywall.rowTitle"),
                            summary: L("settings.ios.paywallSummary"),
                            systemImage: "lock.shield", color: .green)
            }
            .foregroundStyle(.primary)
            pageRow(.offline, storageSummary)
        }

        Section {
            NavigationLink {
                StatisticsView()
            } label: {
                SettingsRow(title: L("stats.statistics"), summary: nil,
                            systemImage: "chart.bar", color: .purple)
            }
        }

        Section { aboutLink }
    }

    private var aboutLink: some View {
        pageRow(.about, "\(L("settings.about.versionLabel")) \(AboutSettingsPage.version)")
    }

    private func pageRow(_ page: SettingsPage, _ summary: String?) -> some View {
        NavigationLink(value: page) {
            SettingsRow(title: page.title, summary: summary,
                        systemImage: page.systemImage, color: page.color)
        }
    }

    @ViewBuilder
    private func destination(_ page: SettingsPage) -> some View {
        switch page {
        case .account:   AccountSettingsPage(onLogout: logout)
        case .reading:   ReadingSettingsPage()
        case .library:   LibrarySettingsPage()
        case .reminders: Form { ReminderTimesSection(onChange: { SettingsSync.push() }) }
        case .offline:   OfflineSettingsPage()
        case .about:     AboutSettingsPage()
        }
    }

    private var storageSummary: String? {
        var parts: [String] = []
        if let serverBytes {
            parts.append("\(L("settings.storage.serverLabel")) \(SettingsSummary.bytes(serverBytes))")
        }
        if let localBytes {
            parts.append("\(L("settings.storage.localLabel")) \(SettingsSummary.bytes(localBytes))")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func refreshSummary() {
        isConfigured = CredentialsStore.shared.isConfigured
        summary = SettingsSummary.current()
    }

    private func loadOverviewData() async {
        guard isConfigured else { return }
        await RetentionStore.shared.refresh()
        refreshSummary()
        localBytes = await Task.detached(priority: .utility) {
            LocalStorageService.totalCacheBytes()
        }.value
        serverBytes = (try? await MerlinAPI.shared.getStorageUsage()).map { Int64($0.totalBytes) }
    }

    // MARK: - Anmeldung

    private var loginSection: some View {
        Section {
            LabeledContent(L("settings.account.urlLabel")) {
                TextField(L("settings.account.urlPlaceholder"), text: $nextcloudUrl)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .multilineTextAlignment(.trailing)
                    .onSubmit { saveURL() }
            }

            Button {
                saveURL()
                startLoginFlow()
            } label: {
                HStack {
                    Label(L("settings.account.loginButtonStandalone"), systemImage: "arrow.right.circle")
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

            if let err = loginFlowError {
                Label(err, systemImage: "xmark.circle.fill")
                    .foregroundStyle(.red)
                    .font(.footnote)
            }
        } header: {
            Text(L("settings.account.sectionHeader"))
        } footer: {
            Text("\(L("settings.account.footer")) \(L("settings.ios.serverHint"))")
        }
    }

    private func saveURL() {
        CredentialsStore.shared.nextcloudUrl = nextcloudUrl
    }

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
                isPolling    = false
                safariLoginURL = nil

                // Pull preferences from server
                if let serverSettings = try? await MerlinAPI.shared.getSettings() {
                    PreferencesStore.shared.loadFromServer(serverSettings)
                    await GeniosLibraryStore.shared.refresh()
                    RetentionStore.shared.apply(serverSettings)
                }

                showLoginSuccess = true
                refreshSummary()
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

    // MARK: - Abmelden

    private func logout() {
        cancelLoginFlow()
        CredentialsStore.shared.clearCredentials()
        // Browser-Session löschen damit beim nächsten Login ein anderer
        // Nextcloud-User gewählt werden kann (kein Cookie-/Session-Carry-over).
        LocalAccountData.clearWebData()
        nextcloudUrl = "https://"
        showLoginSuccess = false
        serverBytes = nil
        localBytes = nil
        path = []
        refreshSummary()
        // Gespeicherte Artikel, Bilder, PDFs, Markierungen, Lesepositionen und
        // offene Änderungen gehören zum bisherigen Konto: nach dem Abmelden
        // sollen sie weder lesbar bleiben noch beim nächsten Login gegen ein
        // anderes Konto abgespielt werden.
        Task { await LocalAccountData.wipe() }
    }

    // MARK: - Helpers

    /// Wraps URL to satisfy `Identifiable` for `.sheet(item:)`.
    private struct IdentifiableURL: Identifiable {
        let id = UUID()
        let url: URL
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
