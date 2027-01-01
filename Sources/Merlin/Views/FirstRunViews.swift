import SwiftUI
import WebKit

// MARK: – Ersteinrichtung
//
// Willkommen → Anmelden → Einrichten → Erster Artikel, wie unter Android.
// Welcher Schritt dran ist, weiß `FirstRunStore`.

struct FirstRunView: View {
    private let store = FirstRunStore.shared
    @AppStorage("merlin_accent_progress_color") private var accentColorHex: String = "#FF3B30"

    var body: some View {
        Group {
            switch store.screen {
            case .welcome:        WelcomeStepView()
            case .connect:        ConnectStepView()
            case .setup:          SetupStepView()
            case .article, .main: FirstArticleStepView()
            }
        }
        .tint(Color(hexString: accentColorHex) ?? .red)
    }
}

// MARK: – Gerüst

/// Eine Seite der Ersteinrichtung: Kopfzeile, scrollender Inhalt und unten
/// der Bereich mit dem Hauptknopf, der immer sichtbar bleibt.
private struct FirstRunPage<Content: View, Footer: View>: View {
    var onBack: (() -> Void)? = nil
    var skipTitle: String? = nil
    var onSkip: (() -> Void)? = nil
    var centered = false
    @ViewBuilder var content: () -> Content
    @ViewBuilder var footer: () -> Footer

    var body: some View {
        VStack(spacing: 0) {
            topBar
            GeometryReader { geo in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) { content() }
                        .frame(maxWidth: 520)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, minHeight: geo.size.height,
                               alignment: centered ? .center : .top)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDismissesKeyboard(.interactively)
            }
            VStack(spacing: 8) { footer() }
                .frame(maxWidth: 520)
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
        }
        .background(Color(.systemBackground))
    }

    @ViewBuilder
    private var topBar: some View {
        if onBack != nil || onSkip != nil {
            HStack {
                if let onBack {
                    Button(action: onBack) {
                        Label(L("common.back"), systemImage: "chevron.left")
                    }
                }
                Spacer()
                if let onSkip, let skipTitle {
                    Button(skipTitle, action: onSkip)
                }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
        }
    }
}

/// Hauptknopf über die ganze Breite.
private struct PrimaryButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .fontWeight(.semibold)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }
}

private struct StepTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.title.bold())
            .accessibilityAddTraits(.isHeader)
    }
}

/// Logo als schlichte PNG (SwiftPM-Builds kompilieren den Asset-Katalog nicht).
private struct MerlinLogo: View {
    let size: CGFloat

    var body: some View {
        if let url = Bundle.module.url(forResource: "merlin-logo", withExtension: "png"),
           let image = UIImage(contentsOfFile: url.path) {
            Image(uiImage: image)
                .resizable()
                .interpolation(.none)
                .scaledToFit()
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        }
    }
}

// MARK: – 1 Willkommen

private struct WelcomeStepView: View {
    private static let setupHelpURL = URL(string: "https://github.com/Dexxes/merlin-server/blob/main/INSTALLATION.md")!

    var body: some View {
        FirstRunPage(centered: true) {
            VStack(spacing: 16) {
                MerlinLogo(size: 96)
                StepTitle(text: L("firstRun.welcome.title"))
                Text(L("firstRun.welcome.body"))
                    .foregroundStyle(.secondary)
                Text(L("firstRun.welcome.serverNote"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                    .padding(.top, 16)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
        } footer: {
            PrimaryButton(title: L("firstRun.welcome.login")) {
                FirstRunStore.shared.go(.connect)
            }
            Link(L("firstRun.welcome.setupHelp"), destination: Self.setupHelpURL)
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
        }
    }
}

// MARK: – 2 Anmelden

private struct LoginPage: Identifiable {
    let id = UUID()
    let url: URL
}

private struct ConnectStepView: View {
    @Environment(ArticlesViewModel.self) private var viewModel

    @State private var address = FirstRunStore.shared.serverAddress
    @StateObject private var loginFlow = LoginFlowService()
    @State private var attempt: Task<Void, Never>? = nil
    @State private var isBusy = false
    @State private var errorMessage: String? = nil
    @State private var loginPage: LoginPage? = nil

    private var canLogin: Bool {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed != "https://" && !isBusy
    }

    var body: some View {
        FirstRunPage(onBack: backAction) {
            StepTitle(text: L("firstRun.connect.title"))
            Text(L("firstRun.connect.body"))
                .foregroundStyle(.secondary)
            addressField
            if let errorMessage {
                Text(errorMessage)
                    .font(.subheadline)
                    .foregroundStyle(.red)
            }
            if isBusy {
                waitingRow
            }
        } footer: {
            PrimaryButton(title: L("common.login"), action: login)
                .disabled(!canLogin)
            Text(L("firstRun.connect.footer"))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .onChange(of: address) { _, new in
            FirstRunStore.shared.serverAddress = new
        }
        // fullScreenCover statt sheet: Wer die Seite wegwischt, bräche sonst
        // unbemerkt ab. Die eigene Leiste trägt „Abbrechen“.
        .fullScreenCover(item: $loginPage) { page in
            NavigationStack {
                SafariLoginView(url: page.url)
                    .ignoresSafeArea(edges: .bottom)
                    .navigationTitle(L("common.login"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(L("common.cancel")) { cancel() }
                        }
                    }
            }
        }
    }

    /// Zurück zum Willkommen gibt es nur vor der ersten Einrichtung.
    private var backAction: (() -> Void)? {
        guard !FirstRunStore.shared.isCompleted else { return nil }
        return {
            cancel()
            FirstRunStore.shared.go(.welcome)
        }
    }

    private var addressField: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(L("firstRun.connect.urlLabel"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField(L("firstRun.connect.urlLabel"), text: $address)
                .keyboardType(.URL)
                .textContentType(.URL)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.go)
                .onSubmit { login() }
                .disabled(isBusy)
        }
        .padding(12)
        .overlay(RoundedRectangle(cornerRadius: 12)
            .strokeBorder(errorMessage == nil ? Color(.separator) : Color.red))
    }

    private var waitingRow: some View {
        HStack(spacing: 8) {
            ProgressView()
            if loginPage != nil {
                Text(L("settings.account.waitingForBrowser"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(L("common.cancel"), role: .cancel) { cancel() }
        }
    }

    private func login() {
        guard canLogin else { return }
        errorMessage = nil
        isBusy = true
        let server = address
        attempt = Task {
            do {
                let url = try await loginFlow.start(serverUrl: server)
                loginPage = LoginPage(url: url)
                try await loginFlow.pollForCredentials()
                loginPage = nil
                // Erneute Anmeldung: Es folgt kein Einrichten, das die
                // Einstellungen holt.
                if FirstRunStore.shared.isCompleted, await ServerSettings.pull() {
                    viewModel.selectedFilter = PreferencesStore.shared.defaultFilter
                }
                FirstRunStore.shared.didLogin()
            } catch {
                // Abgebrochen: `cancel()` hat schon aufgeräumt.
                guard !Task.isCancelled else { return }
                loginPage = nil
                isBusy = false
                errorMessage = LoginFlowService.userMessage(for: error)
            }
        }
    }

    private func cancel() {
        attempt?.cancel()
        attempt = nil
        loginFlow.cancel()
        loginPage = nil
        isBusy = false
    }
}

/// Zeigt die Login-Seite des Servers in einem WKWebView mit nicht-persistentem
/// DataStore. Dadurch gibt es keine geteilten Cookies mit Safari und jeder
/// Login-Versuch startet mit einer frischen Session.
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

// MARK: – 3 Einrichten

private struct SetupStepView: View {
    @Environment(ArticlesViewModel.self) private var viewModel

    /// Akzentfarbe beim Öffnen; `nil`, solange die Einstellungen noch laden.
    @State private var initialAccent: String? = nil
    @State private var showGeniosPicker = false
    @State private var showRetention = false
    private let genios = GeniosLibraryStore.shared
    private let retention = RetentionStore.shared

    private var hasRetention: Bool {
        retention.isSupported && (retention.effectiveDays > 0 || retention.favoritesEffectiveDays > 0)
    }

    var body: some View {
        Group {
            if initialAccent == nil {
                ProgressView()
                    .controlSize(.large)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.systemBackground))
            } else {
                page
            }
        }
        .task { await loadSettings() }
        .sheet(isPresented: $showGeniosPicker) { geniosSheet }
        .sheet(isPresented: $showRetention) { RetentionSheet() }
    }

    private var page: some View {
        // „Später“ statt „Überspringen“: dafür gibt es noch keinen eigenen Text.
        FirstRunPage(skipTitle: L("firstRun.article.later"), onSkip: skip) {
            Label(L("firstRun.setup.loggedIn"), systemImage: "checkmark")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.green)
            StepTitle(text: L("firstRun.setup.title"))
            card(L("onboarding.accentColor.custom")) {
                AccentColorChooser()
            }
            if !genios.libraries.isEmpty {
                libraryCard
            }
            if hasRetention {
                retentionCard
            }
        } footer: {
            PrimaryButton(title: L("common.next"), action: confirm)
        }
    }

    private func card<Content: View>(_ title: String,
                                     @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    private var libraryCard: some View {
        card(L("firstRun.setup.libraryTitle")) {
            Text(L("genios.hint"))
                .font(.footnote)
                .foregroundStyle(.secondary)
            ForEach(genios.selected) { library in
                Label(library.name, systemImage: "checkmark")
                    .font(.footnote)
            }
            Button(L("onboarding.genios.choose")) { showGeniosPicker = true }
                .font(.subheadline.weight(.semibold))
        }
    }

    private var retentionCard: some View {
        card(L("firstRun.setup.retentionTitle")) {
            Text(retention.summaryText)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button(L("firstRun.setup.retentionChange")) { showRetention = true }
                .font(.subheadline.weight(.semibold))
        }
    }

    private var geniosSheet: some View {
        NavigationStack {
            GeniosLibraryPickerView()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("common.done")) { showGeniosPicker = false }
                    }
                }
        }
    }

    /// Ohne geladene Einstellungen entfällt der Schritt.
    private func loadSettings() async {
        guard initialAccent == nil else { return }
        let loaded = await ServerSettings.pull()
        guard !Task.isCancelled else { return }
        guard loaded else {
            FirstRunStore.shared.go(.article)
            return
        }
        viewModel.selectedFilter = PreferencesStore.shared.defaultFilter
        initialAccent = PreferencesStore.shared.accentProgressColorHex
    }

    /// Schickt nichts an den Server; die Farbe gilt wieder wie zuvor.
    private func skip() {
        if let initialAccent {
            PreferencesStore.shared.accentProgressColorHex = initialAccent
        }
        FirstRunStore.shared.go(.article)
    }

    private func confirm() {
        let accent = PreferencesStore.shared.accentProgressColorHex
        if accent != initialAccent {
            Task {
                do {
                    try await MerlinAPI.shared.updateSettings(["accentColor": accent])
                } catch {
                    if case MerlinAPIError.networkError = error {
                        SettingsSyncQueue.shared.markDirty()
                    }
                }
            }
        }
        // Die Frist stand auf der Seite: der Hinweis ist damit erledigt.
        if hasRetention {
            Task { await RetentionStore.shared.acknowledgeNotice() }
        }
        FirstRunStore.shared.go(.article)
    }
}

private struct RetentionSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form { RetentionSection() }
                .navigationTitle(L("firstRun.setup.retentionTitle"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("common.done")) { dismiss() }
                    }
                }
        }
    }
}

// MARK: – 4 Erster Artikel

private struct FirstArticleStepView: View {
    @State private var urlText = ""
    @State private var isSaving = false
    @State private var errorMessage: String? = nil

    private var trimmedURL: String {
        urlText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        FirstRunPage(skipTitle: L("firstRun.article.later"),
                     onSkip: { FirstRunStore.shared.finish() }) {
            StepTitle(text: L("firstRun.article.title"))
            ShareExplanation()
            Text(L("firstRun.article.orPaste"))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
            linkField
            if let errorMessage {
                Text(errorMessage)
                    .font(.subheadline)
                    .foregroundStyle(.red)
            }
        } footer: {
            PrimaryButton(title: L("firstRun.article.save"), action: save)
                .disabled(trimmedURL.isEmpty || isSaving)
                .overlay {
                    if isSaving { ProgressView() }
                }
        }
    }

    private var linkField: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L("firstRun.article.linkLabel"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField(L("firstRun.article.linkLabel"), text: $urlText)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.done)
                    .onSubmit { save() }
            }
            Button(L("firstRun.article.paste")) {
                if let text = UIPasteboard.general.string {
                    urlText = text.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            .font(.subheadline.weight(.semibold))
        }
        .padding(12)
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(.separator)))
    }

    private func save() {
        let url = trimmedURL
        guard !url.isEmpty, !isSaving else { return }
        isSaving = true
        errorMessage = nil
        Task {
            do {
                // Über die API, nicht das ViewModel: die Liste lädt beim
                // Erscheinen nur, solange sie leer ist.
                let article = try await MerlinAPI.shared.createArticle(url: url)
                StatsService.shared.reportLocation(articleId: article.id, eventType: "save")
                FirstRunStore.shared.finish()
            } catch {
                errorMessage = error.localizedDescription
                isSaving = false
            }
        }
    }
}

// MARK: – Teilen-Erklärung

/// „Aus jeder App: Teilen, dann Merlin“ mit angedeuteter Teilen-Reihe.
private struct ShareExplanation: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("firstRun.article.shareIos"))
                .foregroundStyle(.secondary)
            HStack(spacing: 14) {
                placeholder
                placeholder
                MerlinLogo(size: 36)
                    .padding(6)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.tint, lineWidth: 2))
                placeholder
            }
            .padding(16)
            .frame(maxWidth: .infinity)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
            .accessibilityHidden(true)
        }
    }

    private var placeholder: some View {
        RoundedRectangle(cornerRadius: 12)
            .fill(Color(.systemGray4))
            .frame(width: 48, height: 48)
    }
}

/// Die Erklärung als Blatt, aus der leeren Liste.
struct ShareExplanationSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                ShareExplanation()
                    .padding(24)
            }
            .navigationTitle(L("firstRun.emptyList.howToShare"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("common.done")) { dismiss() }
                }
            }
        }
    }
}
