import SwiftUI
import Observation
import UserNotifications
import BackgroundTasks
import MerlinShared

// MARK: – Navigation router

/// Shared observable object that carries deep-link navigation requests from the
/// notification delegate (or other sources) to the view hierarchy.
@MainActor
@Observable
final class AppNavigator {
    static let shared = AppNavigator()
    private init() {}

    /// Set by AppDelegate when the user taps a reminder notification.
    /// ArticleListView observes this and opens the matching article.
    var articleIdToOpen: Int? = nil

    /// Set when "Read in Merlin" (action extension) opens the app with
    /// `merlin://read?url=…`. ArticleListView saves the URL like a shared
    /// link and opens the article in the reader.
    var urlToRead: String? = nil
}

// MARK: – App delegate

/// Handles UNUserNotificationCenter callbacks (notification tap, foreground presentation).
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        UNUserNotificationCenter.current().setNotificationCategories([
            ReminderNotification.category(
                openTitle: L("reminders.action.open"), dismissTitle: L("reminders.action.dismiss")),
        ])
        return true
    }

    // User tapped a notification or one of its buttons. "Open" (and a tap)
    // navigates to the article; both end the reminder on all devices.
    // nonisolated satisfies the protocol's non-actor requirement; we hop to
    // @MainActor explicitly for the AppNavigator mutation.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let content = response.notification.request.content
        guard let articleId = content.userInfo["articleId"] as? Int else {
            completionHandler()
            return
        }
        let remindAt = content.userInfo["remindAt"] as? Int
            ?? Int(response.notification.date.timeIntervalSince1970)
        let open = response.actionIdentifier != ReminderNotification.dismissActionIdentifier
        // Called once the server knows, so iOS keeps a background launch alive.
        nonisolated(unsafe) let done = completionHandler
        Task { @MainActor in
            if open { AppNavigator.shared.articleIdToOpen = articleId }
            await ReminderService.shared.dismiss(articleId: articleId, remindAt: remindAt)
            done()
        }
    }

    // Show notification as banner when the app is already in the foreground.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}

// MARK: – Splash screen

private struct SplashView: View {
    /// Nach einigen Sekunden ohne Antwort blendet der Splash die Frage
    /// "Im Offlinemodus starten?" ein.
    var showOfflinePrompt: Bool
    var onStartOffline: () -> Void

    var body: some View {
        ZStack {
            Color.white.ignoresSafeArea()
            VStack(spacing: 24) {
                if let url = Bundle.module.url(forResource: "merlin-logo", withExtension: "png"),
                   let uiImage = UIImage(contentsOfFile: url.path) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .interpolation(.none)
                        .scaledToFit()
                        .frame(width: 96, height: 96)
                }
                // Ladeindikator bleibt die ganze Splash-Zeit sichtbar.
                ProgressView()
                    .controlSize(.large)
                    .tint(.gray)

                // Immer Platz reservieren, damit Logo/Spinner nicht springen.
                VStack(spacing: 6) {
                    Text(L("splash.slowConnection.message"))
                        .font(.footnote)
                        .foregroundStyle(.gray)
                        .multilineTextAlignment(.center)
                    Button(L("splash.slowConnection.offline"), action: onStartOffline)
                        .font(.footnote.weight(.semibold))
                }
                .opacity(showOfflinePrompt ? 1 : 0)
                .allowsHitTesting(showOfflinePrompt)
                .accessibilityHidden(!showOfflinePrompt)
                .padding(.horizontal, 32)
            }
        }
    }
}

// MARK: – Wurzel

/// Ersteinrichtung bzw. Anmeldung oder die Artikelliste.
private struct RootView: View {
    @Environment(ArticlesViewModel.self) private var viewModel
    private let firstRun = FirstRunStore.shared

    var body: some View {
        Group {
            if firstRun.screen == .main {
                ArticleListView()
            } else {
                FirstRunView()
            }
        }
        // Ohne Anmeldung geteilte Links speichern, sobald angemeldet. Eigener
        // Task: ein Schrittwechsel darf das Speichern nicht abbrechen.
        .onChange(of: firstRun.screen, initial: true) { _, _ in
            Task { await PendingShareSaver.run(viewModel: viewModel) }
        }
    }
}

// MARK: – App

@main
struct MerlinApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var splashVisible = true
    @State private var showOfflinePrompt = false

    /// Nach so vielen Sekunden ohne fertigen ersten Ladevorgang erscheint die Offline-Frage.
    private let offlinePromptDelay: TimeInterval = 3

    /// Reacts to theme changes so the whole app (cards, flyout, sheets)
    /// switches colour scheme immediately — not just the reader.
    @AppStorage("merlin_reader_theme") private var readerThemeRaw: String = "auto"

    private let sharedViewModel = ArticlesViewModel()

    init() {
        // Migrate existing credentials from standard UserDefaults into the shared
        // App Group container so the Share Extension can access them.
        CredentialsStore.shared.migrateToGroupDefaultsIfNeeded()
    }

    /// Maps the reader theme to a SwiftUI colour scheme override.
    /// `.auto` and `.sepia` return `nil` so the system setting is respected.
    private var preferredScheme: ColorScheme? {
        switch ReaderTheme(rawValue: readerThemeRaw) ?? .auto {
        case .dark:         return .dark
        case .light:        return .light
        case .auto, .sepia: return nil
        }
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                RootView()
                    .environment(sharedViewModel)
                    .environment(AppNavigator.shared)

                // Während der Ersteinrichtung gibt es nichts zu laden.
                if splashVisible, FirstRunStore.shared.screen == .main {
                    SplashView(showOfflinePrompt: showOfflinePrompt) {
                        showOfflinePrompt = false
                        sharedViewModel.continueOffline()
                    }
                    .transition(.opacity)
                    .zIndex(1)
                }
            }
            .preferredColorScheme(preferredScheme)
            // Erinnerungen anderer Geräte holen: beim Öffnen und, wann immer iOS
            // es erlaubt, im Hintergrund.
            .onChange(of: scenePhase, initial: true) { _, phase in
                switch phase {
                case .active:
                    FirstRunStore.shared.refresh()
                    Task {
                        await PendingShareSaver.run(viewModel: sharedViewModel)
                        await ReminderService.shared.sync()
                        await ReminderService.shared.requestPermissionIfNeeded()
                    }
                case .background:
                    Self.scheduleReminderRefresh()
                default:
                    break
                }
            }
            .onOpenURL { url in
                if let articleURL = ReadInMerlinLink.articleURL(from: url) {
                    AppNavigator.shared.urlToRead = articleURL
                }
            }
            .animation(.easeOut(duration: 0.3), value: splashVisible)
            .animation(.easeOut(duration: 0.3), value: showOfflinePrompt)
            .task {
                // Server-Settings einmal pro App-Start ziehen ("Server gewinnt"),
                // statt erst beim Öffnen von SettingsView – sonst zeigt z.B. der
                // Reader/Fortschrittsbalken bis zum ersten Settings-Besuch noch die
                // alte/lokale Akzentfarbe statt der zuletzt vom Server gesetzten.
                let startFilter = sharedViewModel.selectedFilter
                if CredentialsStore.shared.isConfigured, await ServerSettings.pull() {
                    // `sharedViewModel.selectedFilter` wurde oben beim App-Start synchron aus dem
                    // lokalen Cache initialisiert (siehe `ArticlesViewModel.selectedFilter`-Property),
                    // BEVOR dieser Block läuft – und `ArticleListView` lädt parallel dazu in ihrem
                    // eigenen `.task` bereits mit diesem (ggf. veralteten) Filter. Ohne diese Zeile
                    // bleibt die Liste auf dem alten lokalen Default stehen, selbst nachdem der
                    // Server-Wert gerade eben korrekt in UserDefaults geschrieben wurde – es gibt
                    // sonst keine reaktive Verbindung zwischen PreferencesStore und dem ViewModel.
                    // `ArticleListView` reagiert per `.onChange(of: viewModel.selectedFilter)` und
                    // lädt dann automatisch mit dem korrekten Filter neu.
                    // Die Liste ist aus dem Cache schon bedienbar: nur umstellen,
                    // wenn inzwischen niemand selbst eine andere Ansicht gewählt hat.
                    if sharedViewModel.selectedFilter == startFilter {
                        sharedViewModel.selectedFilter = PreferencesStore.shared.defaultFilter
                    }
                }
            }
            .task {
                // Show splash at least briefly, then wait for first load to finish.
                // Dauert das zu lange (schlechte Verbindung), erscheint die Frage,
                // ob im Offlinemodus gestartet werden soll.
                let start = Date()
                try? await Task.sleep(nanoseconds: 200_000_000)
                while sharedViewModel.isLoading && sharedViewModel.articles.isEmpty {
                    if !showOfflinePrompt, Date().timeIntervalSince(start) >= offlinePromptDelay {
                        showOfflinePrompt = true
                    }
                    try? await Task.sleep(nanoseconds: 80_000_000)
                }
                splashVisible = false
            }
        }
        .backgroundTask(.appRefresh(Self.reminderRefreshID)) {
            await Self.scheduleReminderRefresh()
            await ReminderService.shared.sync()
            // Im selben Hintergrundfenster: ungelesene Artikel bereitlegen.
            await ArticleBackgroundSync.runIfDue()
        }
    }

    /// Muss in `BGTaskSchedulerPermittedIdentifiers` (Info.plist) stehen.
    private static let reminderRefreshID = "dev.merlin.reminders"

    private static func scheduleReminderRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: reminderRefreshID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}
