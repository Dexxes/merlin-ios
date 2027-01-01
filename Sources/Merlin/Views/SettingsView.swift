import SwiftUI

/// Einstellungen als kurze Übersicht mit Unterseiten (`SettingsPages.swift`),
/// wie `SettingsScreen.kt` unter Android. Nur mit Anmeldung erreichbar, die
/// Anmeldung selbst gehört zur Ersteinrichtung (`FirstRunViews.swift`).
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var path: [SettingsPage] = []
    /// Wird bei jedem Anzeigen der Übersicht neu gelesen (`refreshSummary`).
    @State private var summary = SettingsSummary()
    @State private var serverBytes: Int64? = nil
    @State private var localBytes: Int64? = nil
    @State private var showSiteCredentials = false

    var body: some View {
        NavigationStack(path: $path) {
            Form {
                overviewSections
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
            .task { await loadOverviewData() }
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
        summary = SettingsSummary.current()
    }

    private func loadOverviewData() async {
        // Nach dem Abmelden nichts mehr abfragen.
        guard CredentialsStore.shared.isConfigured else { return }
        await RetentionStore.shared.refresh()
        refreshSummary()
        localBytes = await Task.detached(priority: .utility) {
            LocalStorageService.totalCacheBytes()
        }.value
        serverBytes = (try? await MerlinAPI.shared.getStorageUsage()).map { Int64($0.totalBytes) }
    }

    // MARK: - Abmelden

    private func logout() {
        CredentialsStore.shared.clearCredentials()
        // Browser-Session löschen damit beim nächsten Login ein anderer
        // Nextcloud-User gewählt werden kann (kein Cookie-/Session-Carry-over).
        LocalAccountData.clearWebData()
        // Beim Schließen wechselt `ArticleListView` zum Anmelde-Schritt.
        dismiss()
        // Gespeicherte Artikel, Bilder, PDFs, Markierungen, Lesepositionen und
        // offene Änderungen gehören zum bisherigen Konto: nach dem Abmelden
        // sollen sie weder lesbar bleiben noch beim nächsten Login gegen ein
        // anderes Konto abgespielt werden.
        Task { await LocalAccountData.wipe() }
    }
}
