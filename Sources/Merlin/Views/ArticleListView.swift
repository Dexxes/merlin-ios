import SwiftUI

@MainActor
private final class VisibleCards {
    var ids: Set<Int> = []
}

struct ArticleListView: View {
    @Environment(AppNavigator.self) private var navigator
    @Environment(ArticlesViewModel.self) private var viewModel
    @Environment(\.scenePhase) private var scenePhase

    @StateObject private var piperTTS = PiperAudioService()
    @StateObject private var audio = AudioPlaybackService()

    @State private var selectedArticle: Article? = nil
    @State private var tagSheetArticle: Article? = nil
    /// Datei-Eintrag, für den der Umbenennen-Dialog offen ist.
    @State private var renameArticle: Article? = nil
    @State private var showAddSheet:    Bool = false
    @State private var showShareHelp:   Bool = false
    @State private var showSettings:    Bool = false
    @State private var showTagFilter:   Bool = false
    @State private var activeSwipeId: Int? = nil
    // Custom pull-to-refresh tracking for the card grid — see articleGrid below.
    @State private var cardPullDistance: CGFloat = 0
    @State private var cardRefreshTriggered = false
    private let cardRefreshThreshold: CGFloat = 60
    @AppStorage("merlinIsCardView") private var isCardView: Bool = true
    @AppStorage("merlin_tour_done") private var tourDone: Bool = false
    @AppStorage("merlin_developer_mode") private var developerMode: Bool = false
    @State private var showTour = false
    /// Einmaliger Löschfrist-Hinweis für Nutzer, die die Tour schon kennen.
    @State private var showRetentionNotice = false
    // Schwebende Bedienelemente (CardViewChrome.swift), Karten- und Listenansicht.
    @State private var chromeVisible = true
    /// Nach-oben-Knopf unten rechts, sobald weiter als `scrollToTopThreshold` gescrollt.
    @State private var showScrollToTop = false
    private let scrollToTopThreshold: CGFloat = 300
    /// UIScrollView der sichtbaren Liste, um ihren Schwung stoppen zu können.
    @State private var listScrollView = ScrollViewHolder()
    /// Scroll-Position, ab der die nächste Richtungsänderung zählt.
    @State private var chromeAnchorOffset: CGFloat = 0
    @State private var isCardSearchActive = false
    @FocusState private var cardSearchFocused: Bool
    @State private var statusBarHeight: CGFloat = 0
    @State private var showReminders = false
    @State private var showMerlinApps = false
    @State private var showTagSheet = false
    /// Breiter als hoch: Kartenansicht zweispaltig.
    @State private var isLandscape = false
    /// Gerade sichtbare Karten, als Klasse, damit Scrollen nichts neu zeichnet.
    @State private var visibleCards = VisibleCards()

    var body: some View {
        NavigationStack {
            Group {
                if viewModel.filteredArticles.isEmpty && !viewModel.isLoading {
                    emptyView
                } else {
                    if isCardView { articleGrid } else { articleList }
                }
            }
            .overlay(alignment: .top) {
                cardStatusBarFade
            }
            .overlay(alignment: .top) {
                cardTopChrome
            }
            .overlay(alignment: .bottom) {
                if !cardSearchFocused {
                    CardViewBottomBar(viewModel: viewModel) { showTagSheet = true }
                        .padding(.bottom, 8)
                        .offset(y: chromeVisible ? 0 : 140)
                        .opacity(chromeVisible ? 1 : 0)
                        .allowsHitTesting(chromeVisible)
                        .transition(.opacity)
                }
            }
            .navigationTitle(viewModel.selectedFilter.label)
            .navigationBarTitleDisplayMode(.inline)
            // Keine Navigationsleiste: schwebende Glas-Knöpfe (cardTopChrome /
            // CardViewBottomBar) in Karten- und Listenansicht, auch statt des
            // früheren Seitenmenüs und der Suchleiste (.searchable).
            .toolbar(.hidden, for: .navigationBar)
            .task {
                if viewModel.articles.isEmpty {
                    await viewModel.load()
                }
                if viewModel.allTags.isEmpty {
                    await viewModel.loadTags()
                }
            }
            .onChange(of: viewModel.selectedFilter) { _, _ in
                showChrome()
                Task { await viewModel.load() }
            }
            .onChange(of: isCardView) { _, _ in
                showChrome()
                // Die neue Ansicht beginnt oben und meldet das nicht von selbst.
                showScrollToTop = false
                closeCardSearch()
            }
            .onChange(of: scenePhase) { old, new in
                // Reload whenever the app comes back from the background / a task
                // so the list always reflects the latest articles.
                if old != .active && new == .active && !viewModel.articles.isEmpty {
                    Task { await viewModel.load() }
                }
            }
            .alert(L("common.error"), isPresented: .init(
                get: { viewModel.error != nil },
                set: { if !$0 { viewModel.error = nil } }
            )) {
                Button(L("common.ok")) { viewModel.error = nil }
            } message: {
                Text(viewModel.error ?? "")
            }
            .sheet(isPresented: $showAddSheet) {
                AddArticleSheet(viewModel: viewModel)
            }
            .sheet(isPresented: $showSettings, onDismiss: {
                guard CredentialsStore.shared.isConfigured else {
                    piperTTS.stop()
                    audio.stop()
                    viewModel.resetAfterLogout()
                    FirstRunStore.shared.didLogout()
                    return
                }
                Task { await viewModel.load() }
            }) {
                SettingsView()
            }
            // Deep-link: notification tapped → open article
            .onChange(of: navigator.articleIdToOpen) { _, id in
                openArticle(id: id)
            }
            .onChange(of: viewModel.articles) { _, _ in
                // Retry after articles finish loading (app was cold-started by tap)
                openArticle(id: navigator.articleIdToOpen)
            }
            // Deep-link: "Read in Merlin" from the share sheet → save and open
            .onChange(of: navigator.urlToRead, initial: true) { _, url in
                readURL(url)
            }
            .sheet(isPresented: $showTagFilter) {
                TagFilterSheet(
                    allTags: viewModel.allTags,
                    excludedTagIds: viewModel.excludedTagIds,
                    onToggle: { tagId in viewModel.toggleTagExclusion(tagId) },
                    onClearAll: { viewModel.excludedTagIds.removeAll() }
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
            .renameFileAlert(article: $renameArticle, viewModel: viewModel)
            .sheet(item: $tagSheetArticle) { article in
                ArticleTagSheet(
                    article: article,
                    allTags: viewModel.allTags
                ) { tagIds in
                    Task { await viewModel.setTags(for: article, tagIds: tagIds) }
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
            .fullScreenCover(item: $selectedArticle) { article in
                ArticleReaderView(
                    article: article,
                    initialFraction: resolvedInitialFraction(for: article),
                    viewModel: viewModel,
                    onNavigateNext: nextArticle(after: article).map { next in { selectedArticle = next } },
                    piperTTS: piperTTS,
                    audio: audio
                )
            }
            // ── Shake-to-undo ──────────────────────────────────────────────
            .onShake {
                guard viewModel.canUndo else { return }
                Task { await viewModel.undo() }
            }
            .overlay(alignment: .top) {
                // Undo confirmation wins over the archive confirmation — undo()
                // clears archiveToast, so both never compete for the slot.
                if let msg = viewModel.undoToast {
                    UndoToast(message: msg)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: viewModel.undoToast)
                        .padding(.top, 8)
                } else if let msg = viewModel.archiveToast {
                    ArchiveToast(message: msg) {
                        Task { await viewModel.undo() }
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .animation(.spring(response: 0.35, dampingFraction: 0.8), value: viewModel.archiveToast)
                    .padding(.top, 8)
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                if audio.hasContent {
                    audioMiniPlayer
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                if piperTTS.hasContent {
                    persistentMiniPlayer
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: piperTTS.hasContent)
        .animation(.easeInOut(duration: 0.25), value: audio.hasContent)
        // Nur eine Tonquelle gleichzeitig: TTS und Artikel-Audio pausieren sich gegenseitig.
        .onChange(of: piperTTS.isPlaying) { _, playing in
            if playing, audio.isPlaying { audio.pause() }
        }
        .onChange(of: audio.isPlaying) { _, playing in
            if playing, piperTTS.isPlaying { piperTTS.pause() }
        }
        .sheet(isPresented: $showReminders) { RemindersView() }
        .sheet(isPresented: $showShareHelp) { ShareExplanationSheet() }
        .sheet(isPresented: $showMerlinApps) { MerlinAppsView() }
        .sheet(isPresented: $showTagSheet) {
            TagNavigationSheet(viewModel: viewModel)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .overlay {
            if showTour {
                OnboardingTourView(isPresented: $showTour)
                    .ignoresSafeArea()
                    .zIndex(100)
            }
        }
        .onAppear {
            statusBarHeight = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .first?.windows.first?.safeAreaInsets.top ?? 0
            if !tourDone || developerMode { showTour = true }
            updateRetentionNotice()
        }
        .onChange(of: tourDone) { _, done in
            if !done { showTour = true }
        }
        .onChange(of: RetentionStore.shared.noticeRequired) { _, _ in updateRetentionNotice() }
        .onChange(of: showTour) { _, _ in updateRetentionNotice() }
        .alert(L("onboarding.retention.title"), isPresented: $showRetentionNotice) {
            Button(L("onboarding.retention.openSettings")) {
                Task { await RetentionStore.shared.acknowledgeNotice() }
                showSettings = true
            }
            Button(L("onboarding.retention.gotIt"), role: .cancel) {
                Task { await RetentionStore.shared.acknowledgeNotice() }
            }
        } message: {
            Text(RetentionStore.shared.summaryText)
        }
    }

    /// Der Server meldet eine neue oder kürzere Löschfrist: Hinweis zeigen,
    /// sofern nicht gerade die Tour läuft.
    private func updateRetentionNotice() {
        if RetentionStore.shared.noticeRequired, tourDone, !showTour {
            showRetentionNotice = true
        }
    }

    // MARK: – Sub-views

    // MARK: Persistent mini player (visible in list while audio plays in background)

    private var currentlyPlayingTitle: String? {
        guard let id = piperTTS.currentArticleId else { return nil }
        return viewModel.articles.first(where: { $0.id == id })?.title
    }

    private var persistentMiniPlayer: some View {
        VStack(spacing: 0) {
            Divider()
            VStack(spacing: 6) {
                // ── Controls row ─────────────────────────────────────────────
                HStack(spacing: 10) {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 20)

                    // Scrolling article title
                    MarqueeText(
                        text: currentlyPlayingTitle ?? L("articleList.miniPlayer.fallbackTitle"),
                        font: .caption.weight(.medium)
                    )
                    .foregroundStyle(.primary)

                    // Play/pause or loading spinner
                    if piperTTS.isPlaying || piperTTS.isPaused {
                        Button { piperTTS.togglePlayPause() } label: {
                            Image(systemName: piperTTS.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 17, weight: .medium))
                                .frame(width: 30, height: 30)
                        }
                    } else if piperTTS.isLoading {
                        ProgressView()
                            .progressViewStyle(.circular)
                            .scaleEffect(0.7)
                            .frame(width: 30, height: 30)
                    }

                    // Stop button
                    Button { piperTTS.stop() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 26, height: 30)
                    }
                }

                // ── Progress bar (indented to align with title) ───────────────
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.secondary.opacity(0.2))
                            .frame(height: 3)
                        Capsule()
                            .fill(Color.accentColor)
                            .frame(width: geo.size.width * piperTTS.progress, height: 3)
                    }
                    .frame(maxHeight: .infinity)
                }
                .frame(height: 3)
                .padding(.leading, 30) // align with title
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.bar)
            .contentShape(Rectangle())
            .onTapGesture {
                if let articleId = piperTTS.currentArticleId,
                   let article = viewModel.articles.first(where: { $0.id == articleId }) {
                    selectedArticle = article
                }
            }
        }
    }

    // MARK: Audio mini player (Artikel-Audio läuft weiter, während man in der Liste stöbert)

    private var audioMiniPlayer: some View {
        VStack(spacing: 0) {
            Divider()
            VStack(spacing: 6) {
                HStack(spacing: 10) {
                    Group {
                        if let cover = audio.coverURL {
                            CachedAsyncImage(url: cover) { image in
                                image.scaledToFill()
                            } placeholder: {
                                Color.secondary.opacity(0.2)
                            }
                        } else {
                            Color.secondary.opacity(0.2)
                                .overlay { Image(systemName: "waveform").foregroundStyle(.secondary) }
                        }
                    }
                    .frame(width: 34, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                    MarqueeText(
                        text: audio.title.isEmpty ? L("articleList.miniPlayer.fallbackTitle") : audio.title,
                        font: .caption.weight(.medium)
                    )
                    .foregroundStyle(.primary)

                    Button { audio.skip(by: -AudioPlaybackService.skipBackSeconds) } label: {
                        Image(systemName: "gobackward.15")
                            .font(.system(size: 16))
                            .frame(width: 30, height: 30)
                    }
                    .accessibilityLabel(L("audioPlayer.skipBack"))

                    Button { audio.togglePlayPause() } label: {
                        Group {
                            if audio.isBuffering {
                                ProgressView().progressViewStyle(.circular).scaleEffect(0.7)
                            } else {
                                Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 17, weight: .medium))
                            }
                        }
                        .frame(width: 30, height: 30)
                    }
                    .accessibilityLabel(audio.isPlaying ? L("audioPlayer.pause") : L("audioPlayer.play"))

                    Button { audio.skip(by: AudioPlaybackService.skipForwardSeconds) } label: {
                        Image(systemName: "goforward.30")
                            .font(.system(size: 16))
                            .frame(width: 30, height: 30)
                    }
                    .accessibilityLabel(L("audioPlayer.skipForward"))

                    Button { audio.stop() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 26, height: 30)
                    }
                    .accessibilityLabel(L("common.close"))
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.secondary.opacity(0.2)).frame(height: 3)
                        Capsule().fill(Color.accentColor)
                            .frame(width: geo.size.width * audio.progress, height: 3)
                    }
                    .frame(maxHeight: .infinity)
                }
                .frame(height: 3)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.bar)
            .contentShape(Rectangle())
            .onTapGesture {
                if let articleId = audio.currentArticleId,
                   let article = viewModel.articles.first(where: { $0.id == articleId }) {
                    selectedArticle = article
                }
            }
        }
    }

    /// Echte Archiv-Ansicht (nicht die Tag-Ansicht, die über einem Archiv-Filter
    /// liegen kann): dort keine Archiv-Aktion und keine Archiv-Markierung.
    private var isArchiveView: Bool {
        viewModel.selectedTagId == nil && viewModel.selectedFilter.kind == .archive
    }

    /// Zeigt im Querformat (breiter als hoch) zwei Kartenspalten.
    private var articleGrid: some View {
        ScrollViewReader { scrollProxy in
        Group {
            if isLandscape {
                cardColumns
            } else {
                cardList
            }
        }
        // Ohne Sicherheitsabstände messen, sonst macht die Tastatur beim Suchen
        // aus dem Hochformat ein „Querformat“.
        .background {
            Color.clear
                .onGeometryChange(for: Bool.self) { proxy in
                    proxy.size.width > proxy.size.height
                } action: { landscape in
                    setLandscape(landscape, proxy: scrollProxy)
                }
                .ignoresSafeArea()
        }
        .listStyle(.plain)
        // Neue Karten nach einer Aktualisierung einschieben, die übrigen rücken nach.
        .animation(.easeInOut(duration: 0.4), value: viewModel.newArticlesRevision)
        .scrollContentBackground(.hidden)
        // Platz für die schwebenden Knöpfe oben und die Leiste unten.
        .contentMargins(.top, 52, for: .scrollContent)
        .hidesTopScrollEdgeEffect()
        .contentMargins(.bottom, 72, for: .scrollContent)
        // Custom pull-to-refresh instead of .refreshable: the native UIRefreshControl
        // it produces still renders misplaced next to .searchable's search bar (the
        // iOS 26 SwiftUI bug noted on ArticleCardView's RowSwipeGesture), and there's
        // no supported way to reposition or hide just that one control. Tracking the
        // pull ourselves sidesteps it — there's no native control left to go wrong,
        // and our own indicator can fade in from the very first pixel of the pull
        // instead of only appearing once the load is already under way.
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            max(0, -(geometry.contentOffset.y + geometry.contentInsets.top))
        } action: { _, newValue in
            cardPullDistance = newValue
        }
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top
        } action: { _, offset in
            updateChromeVisibility(offset: offset)
        }
        .onChange(of: cardPullDistance) { _, newValue in
            if newValue >= cardRefreshThreshold, !cardRefreshTriggered, !viewModel.isLoading {
                cardRefreshTriggered = true
                Task { await viewModel.load() }
            } else if newValue < 1 {
                // Back near rest (released without reaching the threshold, or the
                // triggered load already sprang the list back) — re-arm for the
                // next pull.
                cardRefreshTriggered = false
            }
        }
        .overlay(alignment: .top) {
            // Single indicator that never touches the scroll view's layout: it
            // fades in with the live pull and stays while the load runs. Reserving
            // space via .safeAreaInset changed contentInsets.top, which feeds back
            // into cardPullDistance (see onScrollGeometryChange above) and made
            // the list jump when scrolled to the top during a load.
            if cardPullDistance >= 1 || viewModel.isLoading {
                ProgressView()
                    .padding(10)
                    .background(.regularMaterial, in: Circle())
                    .padding(.top, 60) // unter den schwebenden Knöpfen
                    .opacity(viewModel.isLoading ? 1 : min(1, cardPullDistance / cardRefreshThreshold))
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: viewModel.isLoading)
        .background(Color(.systemGroupedBackground))
        .overlay(alignment: .bottomTrailing) {
            scrollToTopButton(scrollProxy)
        }
        }
    }

    // Echte List-Zeilen statt eines einzelnen LazyVGrid als Row-Inhalt: Als
    // einzelne List-Zeile verwirrte das Grid die Positionsberechnung von
    // .refreshable in Kombination mit .searchable (Ladeindikator sprang über
    // die Suchleiste).
    private var cardList: some View {
        List {
            ForEach(viewModel.filteredArticles) { article in
                articleCard(article)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(ScrollViewGrabber(holder: listScrollView))
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
            loadMoreFooter
                .listRowBackground(Color.clear)
        }
    }

    // Kein List: Zwei Karten in einer List-Zeile teilten sich Kontextmenü und
    // Hervorhebung beim langen Drücken.
    private var cardColumns: some View {
        ScrollView {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 2),
                spacing: 12
            ) {
                Section {
                    ForEach(viewModel.filteredArticles) { article in
                        articleCard(article)
                            .background(ScrollViewGrabber(holder: listScrollView))
                    }
                } footer: {
                    loadMoreFooter
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
    }

    private func articleCard(_ article: Article) -> some View {
        ArticleCardView(
            article: article,
            onToggleFavorite: { Task { await viewModel.toggleFavorite(article) } },
            onToggleArchive:  { Task { await viewModel.toggleArchive(article) } },
            onDelete:         { Task { await viewModel.delete(article) } },
            onEditTags:       { tagSheetArticle = article },
            onRename:         { renameArticle = article },
            onTap:            { selectedArticle = article },
            showFavoriteAction: viewModel.selectedFilter.kind != .favorites,
            showArchiveAction:  !isArchiveView,
            showArchivedState:  !isArchiveView
        )
        .onAppear {
            visibleCards.ids.insert(article.id)
            viewModel.loadMoreIfNeeded(currentItem: article)
        }
        .onDisappear { visibleCards.ids.remove(article.id) }
    }

    /// Beim Drehen wechselt die Scroll-Ansicht; ist schon weiter gescrollt,
    /// danach wieder zur obersten sichtbaren Karte springen.
    private func setLandscape(_ landscape: Bool, proxy: ScrollViewProxy) {
        guard landscape != isLandscape else { return }
        let anchor = showScrollToTop
            ? viewModel.filteredArticles.first { visibleCards.ids.contains($0.id) }?.id
            : nil
        visibleCards.ids.removeAll()
        isLandscape = landscape
        if let anchor {
            DispatchQueue.main.async { proxy.scrollTo(anchor, anchor: .top) }
        }
    }

    // MARK: Schwebende Bedienelemente (Karten- und Listenansicht)

    private var tagFilterIcon: some View {
        ZStack(alignment: .topTrailing) {
            Image(systemName: "eye.slash")
                .font(.system(size: 16))
            if !viewModel.excludedTagIds.isEmpty {
                Text("\(viewModel.excludedTagIds.count)")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 3)
                    .padding(.vertical, 1)
                    .background(.blue, in: Capsule())
                    .offset(x: 8, y: -6)
            }
        }
    }

    /// „Archivierte ausblenden“: erster Punkt im Zahnrad-Menü der Tag-Ansicht.
    private var hideArchivedToggle: some View {
        Toggle(isOn: Binding(
            get: { !viewModel.showArchivedInTagView },
            set: { hide in
                viewModel.showArchivedInTagView = !hide
                Task { await viewModel.load() }
            }
        )) {
            Label(L("articleList.hideArchived"), systemImage: "eye.slash")
        }
    }

    /// Oben: Filter links, Lupe und „+“ rechts; nach Tippen auf die Lupe
    /// stattdessen das Suchfeld mit Schließen-Knopf.
    private var cardTopChrome: some View {
        HStack(spacing: 8) {
            if isCardSearchActive {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField(L("articleList.searchPlaceholder"), text: Bindable(viewModel).searchQuery)
                        .focused($cardSearchFocused)
                        .submitLabel(.search)
                        .autocorrectionDisabled()
                        .onSubmit { cardSearchFocused = false }
                    if !viewModel.searchQuery.isEmpty {
                        Button {
                            viewModel.searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: 44)
                .floatingGlassCapsule()

                Button { closeCardSearch() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .floatingGlassCircle()
                .accessibilityLabel(L("common.close"))
            } else {
                // Filter, Erinnerungen und Einstellungen ersetzen hier das
                // Seitenmenü. Das Zahnrad öffnet ein Menü, weil auch
                // Ansichtswechsel und App-Tour aus dem Seitenmenü hier landen.
                HStack(spacing: 0) {
                    // In der Einzel-Tag-Ansicht ergibt der Tag-Filter keinen
                    // Sinn; dort steht „Archivierte ausblenden“ im Zahnrad-Menü.
                    if viewModel.selectedTagId == nil {
                        Button { showTagFilter = true } label: {
                            tagFilterIcon
                                .frame(width: 46, height: 44)
                                .contentShape(Rectangle())
                        }

                        chromeDivider
                    }

                    Button { showReminders = true } label: {
                        Image(systemName: "bell")
                            .font(.system(size: 17, weight: .medium))
                            .frame(width: 46, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(L("reminders.list.title"))

                    chromeDivider

                    Menu {
                        if viewModel.selectedTagId != nil {
                            hideArchivedToggle
                        }
                        Button { showSettings = true } label: {
                            Label(L("common.settings"), systemImage: "gearshape")
                        }
                        Button { showMerlinApps = true } label: {
                            Label(L("settings.apps.title"), systemImage: "laptopcomputer.and.iphone")
                        }
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) { isCardView.toggle() }
                        } label: {
                            if isCardView {
                                Label(L("navigationMenu.listView"), systemImage: "rectangle.grid.1x2")
                            } else {
                                Label(L("navigationMenu.cardView"), systemImage: "square.grid.2x2")
                            }
                        }
                        Button {
                            // Zurücksetzen löst onChange(of: tourDone) aus und zeigt die Tour.
                            // Auch die Hinweiskarte im Reader kommt wieder.
                            FirstRunStore.shared.readerHintsSeen = false
                            tourDone = false
                        } label: {
                            Label(L("navigationMenu.appTour"), systemImage: "questionmark.circle")
                        }
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.system(size: 17, weight: .medium))
                            .frame(width: 46, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(L("common.settings"))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.primary)
                .floatingGlassCapsule()

                Spacer(minLength: 0)

                HStack(spacing: 0) {
                    Button { openCardSearch() } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 17, weight: .medium))
                            .frame(width: 46, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(L("articleList.searchPlaceholder"))

                    chromeDivider

                    Button { showAddSheet = true } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 18, weight: .medium))
                            .frame(width: 46, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(L("addArticle.title"))
                    .onGeometryChange(for: CGRect.self) { proxy in
                        proxy.frame(in: .global)
                    } action: { frame in
                        LiveTourAnchors.plusButton = frame
                    }
                    .onDisappear { LiveTourAnchors.plusButton = nil }
                }
                .buttonStyle(.plain)
                .foregroundStyle(.primary)
                .floatingGlassCapsule()
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .offset(y: chromeVisible || isCardSearchActive ? 0 : -140)
        .opacity(chromeVisible || isCardSearchActive ? 1 : 0)
        .allowsHitTesting(chromeVisible || isCardSearchActive)
    }

    /// Schwebt unten rechts; steht über der unteren Leiste, solange diese
    /// sichtbar ist, weil daneben auf dem iPhone kein Platz ist.
    @ViewBuilder
    private func scrollToTopButton(_ proxy: ScrollViewProxy) -> some View {
        if showScrollToTop, !cardSearchFocused {
            Button {
                guard let firstId = viewModel.filteredArticles.first?.id else { return }
                // Solange die Liste noch ausrollt, verpufft scrollTo: erst anhalten,
                // dann im nächsten Durchlauf nach oben scrollen.
                listScrollView.scrollView?.stopScrollingAndZooming()
                DispatchQueue.main.async {
                    withAnimation { proxy.scrollTo(firstId, anchor: .top) }
                }
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .floatingGlassCircle()
            .accessibilityLabel(L("articleList.scrollToTop"))
            .padding(.trailing, 16)
            .padding(.bottom, chromeVisible ? 64 : 8)
            .transition(.scale.combined(with: .opacity))
        }
    }

    private var chromeDivider: some View {
        Rectangle()
            .fill(Color.secondary.opacity(0.35))
            .frame(width: 0.5, height: 22)
    }

    /// Leichter Verlauf hinter der Statusleiste, damit Uhrzeit und Akku über
    /// darunter durchscrollenden Karten lesbar bleiben.
    private var cardStatusBarFade: some View {
        LinearGradient(
            colors: [Color(.systemGroupedBackground), Color(.systemGroupedBackground).opacity(0)],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: statusBarHeight + 8)
        .offset(y: -statusBarHeight)
        .allowsHitTesting(false)
    }

    private func openCardSearch() {
        withAnimation(.easeInOut(duration: 0.2)) { isCardSearchActive = true }
        DispatchQueue.main.async { cardSearchFocused = true }
    }

    private func closeCardSearch() {
        guard isCardSearchActive else { return }
        cardSearchFocused = false
        viewModel.searchQuery = ""
        withAnimation(.easeInOut(duration: 0.2)) { isCardSearchActive = false }
    }

    private func showChrome() {
        guard !chromeVisible else { return }
        withAnimation(.easeInOut(duration: 0.22)) { chromeVisible = true }
    }

    /// Runterscrollen blendet die schwebenden Elemente aus, Hochscrollen
    /// wieder ein. Erst nach 24 pt in die neue Richtung, damit kleine
    /// Zitterbewegungen nichts auslösen; ganz oben sind sie immer sichtbar.
    private func updateChromeVisibility(offset: CGFloat) {
        let isFarDown = offset > scrollToTopThreshold
        if isFarDown != showScrollToTop {
            withAnimation(.easeInOut(duration: 0.2)) { showScrollToTop = isFarDown }
        }
        if offset <= 10 {
            chromeAnchorOffset = offset
            showChrome()
            return
        }
        if chromeVisible {
            if offset < chromeAnchorOffset {
                chromeAnchorOffset = offset
            } else if offset - chromeAnchorOffset > 24, !isCardSearchActive {
                chromeAnchorOffset = offset
                withAnimation(.easeInOut(duration: 0.22)) { chromeVisible = false }
            }
        } else {
            if offset > chromeAnchorOffset {
                chromeAnchorOffset = offset
            } else if chromeAnchorOffset - offset > 24 {
                chromeAnchorOffset = offset
                showChrome()
            }
        }
    }

    private var articleList: some View {
        ScrollViewReader { scrollProxy in
        List {
            ForEach(viewModel.filteredArticles) { article in
                Button {
                    selectedArticle = article
                } label: {
                    ArticleRowView(
                        article: article,
                        activeSwipeId: $activeSwipeId,
                        showThumbnail:      true,
                        onToggleFavorite:   { Task { await viewModel.toggleFavorite(article) } },
                        onToggleArchive:    { Task { await viewModel.toggleArchive(article) } },
                        onDelete:           { Task { await viewModel.delete(article) } },
                        onEditTags:         { tagSheetArticle = article },
                        onRename:           { renameArticle = article },
                        showFavoriteAction: viewModel.selectedFilter.kind != .favorites,
                        showArchiveAction:  !isArchiveView,
                        showArchivedState:  !isArchiveView
                    )
                }
                .buttonStyle(.plain)
                .background(ScrollViewGrabber(holder: listScrollView))
                .onAppear { viewModel.loadMoreIfNeeded(currentItem: article) }
            }
            loadMoreFooter
        }
        .listStyle(.plain)
        // Platz für die schwebenden Knöpfe oben und die Leiste unten.
        .contentMargins(.top, 52, for: .scrollContent)
        .hidesTopScrollEdgeEffect()
        .contentMargins(.bottom, 72, for: .scrollContent)
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top
        } action: { _, offset in
            updateChromeVisibility(offset: offset)
        }
        .refreshable { await viewModel.load() }
        .overlay(alignment: .bottomTrailing) {
            scrollToTopButton(scrollProxy)
        }
        }
    }

    /// Letzte Zeile der Card- und Listenansicht, solange der Server ältere
    /// Artikel hat: Spinner beim Nachladen, nach einem Fehler ein Button
    /// zum erneuten Versuch. `.task(id:)` stößt das Nachladen auch dann an,
    /// wenn die Zeile nach einer Seite sichtbar bleibt (z. B. weil Tag-Filter,
    /// Suche oder „Weiterlesen“ alle neuen Artikel ausblenden) – `onAppear` der Artikelzeilen
    /// feuert dann nicht erneut.
    @ViewBuilder
    private var loadMoreFooter: some View {
        if viewModel.loadMoreFailed {
            Button(L("articleList.loadMore.retryButton")) {
                viewModel.retryLoadMore()
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .listRowSeparator(.hidden)
        } else if viewModel.hasMoreArticles {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .listRowSeparator(.hidden)
                .task(id: "\(viewModel.articles.count)|\(viewModel.rawOffset)") { viewModel.loadMore() }
        }
    }

    /// Die Hauptansicht „Ungelesen“ ohne einen einzigen Artikel: dort erklärt
    /// die leere Liste, wie man Artikel speichert.
    private var isMainListEmpty: Bool {
        viewModel.selectedTagId == nil && viewModel.selectedFilter == .pagesUnread
            && viewModel.searchQuery.isEmpty && viewModel.articles.isEmpty
    }

    private var emptyView: some View {
        GeometryReader { geo in
            ScrollView {
                emptyContent
                    .frame(maxWidth: .infinity, minHeight: max(0, geo.size.height - 120))
            }
            // Platz für die schwebenden Knöpfe oben und die Leiste unten.
            .contentMargins(.top, 52, for: .scrollContent)
            .contentMargins(.bottom, 68, for: .scrollContent)
            .refreshable { await viewModel.load() }
        }
        .onAppear { showChrome() }
    }

    private var emptyContent: some View {
        VStack(spacing: 12) {
            Image(systemName: viewModel.selectedFilter.systemImage)
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(L("articleList.emptyState.title"))
                .font(.headline)
            Text(isMainListEmpty ? L("firstRun.emptyList.body") : emptyMessage)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
            if isMainListEmpty {
                Button(L("firstRun.emptyList.addLink")) { showAddSheet = true }
                    .buttonStyle(.borderedProminent)
                Button(L("firstRun.emptyList.howToShare")) { showShareHelp = true }
            }
            Button(L("articleList.emptyState.refreshButton")) {
                Task { await viewModel.load() }
            }
            .buttonStyle(.bordered)
            .padding(.top, 4)
        }
    }

    // MARK: – Helpers

    private var emptyMessage: String {
        if let name = viewModel.selectedTagName {
            return String(format: L("articleList.emptyState.taggedMessage"), name)
        }
        switch viewModel.selectedFilter {
        case .pagesContinue:   return L("articleList.emptyState.continueReadingMessage")
        case .pagesUnread:     return L("articleList.emptyState.allMessage")
        case .pagesFavorites:  return L("articleList.emptyState.favoritesMessage")
        case .pagesArchive:    return L("articleList.emptyState.archiveMessage")
        case .videosContinue:  return L("articleList.emptyState.continueWatchingMessage")
        case .videosUnread:    return L("articleList.emptyState.unseenMessage")
        case .videosFavorites: return L("articleList.emptyState.favoritesMessage")
        case .videosArchive:   return L("articleList.emptyState.archiveMessage")
        case .audioContinue:   return L("articleList.emptyState.continueListeningMessage")
        case .audioUnread:     return L("articleList.emptyState.unheardMessage")
        case .audioFavorites:  return L("articleList.emptyState.favoritesMessage")
        case .audioArchive:    return L("articleList.emptyState.archiveMessage")
        case .filesUnread:     return L("articleList.emptyState.filesMessage")
        case .filesFavorites:  return L("articleList.emptyState.favoritesMessage")
        case .filesArchive:    return L("articleList.emptyState.archiveMessage")
        }
    }

    private func nextArticle(after article: Article) -> Article? {
        let list = viewModel.filteredArticles
        guard let idx = list.firstIndex(where: { $0.id == article.id }),
              idx + 1 < list.count else { return nil }
        return list[idx + 1]
    }

    /// Löst die wiederherzustellende Leseposition (Fraktion 0…1) aus lokalem und
    /// Server-Wert per Last-Write-Wins auf: der Eintrag mit dem neueren
    /// `scrollUpdatedAt` gewinnt. Respektiert die `resumeOnOpen`-Einstellung.
    /// Hinweis: nutzt den Server-Wert aus dem (ggf. zuletzt aktualisierten)
    /// Listen-Artikel – eine an einem anderen Gerät gespeicherte Position wird
    /// also erst nach einem Listen-Refresh sichtbar.
    private func resolvedInitialFraction(for article: Article) -> CGFloat {
        guard PreferencesStore.shared.resumeOnOpen else { return 0 }
        let localTs  = PreferencesStore.shared.savedScrollTimestamp(for: article.id)
        let localPct = PreferencesStore.shared.savedScrollProgress(for: article.id)
        let serverTs  = article.scrollUpdatedAt ?? 0
        let serverPct = CGFloat(article.scrollProgress ?? 0)
        return serverTs > localTs ? serverPct : localPct
    }

    /// Handles "Read in Merlin": opens the article if this URL is already in
    /// the list, otherwise saves it like a shared link and opens it right away.
    /// The reader shows the processing spinner until the server has extracted
    /// the content (the view model polls for it after `addArticle`).
    private func readURL(_ url: String?) {
        guard let url else { return }
        navigator.urlToRead = nil
        guard CredentialsStore.shared.isConfigured else {
            viewModel.error = L("readInMerlin.errorNotLoggedIn")
            return
        }
        Task {
            // Cold start: let the first load finish so a saved article is found.
            for _ in 0..<50 where viewModel.isLoading {
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            if let existing = viewModel.articles.first(where: { $0.url == url }) {
                selectedArticle = existing
                return
            }
            do {
                selectedArticle = try await viewModel.addArticle(url: url)
            } catch {
                viewModel.error = String(format: L("readInMerlin.errorSave"), error.localizedDescription)
            }
        }
    }

    /// Opens the article with `id`, resolving it from the loaded list, a direct
    /// fetch, or the offline cache (in that order); clears the navigator request.
    private func openArticle(id: Int?) {
        guard let id else { return }
        if let article = viewModel.articles.first(where: { $0.id == id }) {
            selectedArticle = article
            navigator.articleIdToOpen = nil
            return
        }
        // Not in the currently loaded (filtered) list. This happens e.g. when a
        // reminder fires for an article that was archived in the meantime: the
        // default "All"/Unread filter excludes archived articles, so the lookup
        // above silently found nothing and the notification tap used to appear
        // to do nothing. Fall back to fetching the article directly by id
        // (archive status doesn't restrict single-article GETs), then fall back
        // to the offline cache (which is not filter-scoped) if we're offline.
        Task {
            if let fetched = try? await MerlinAPI.shared.getArticle(id) {
                selectedArticle = fetched
                navigator.articleIdToOpen = nil
            } else if let cached = await ArticleCacheService.shared.article(id: id) {
                selectedArticle = cached
                navigator.articleIdToOpen = nil
            } else {
                // Article is truly gone (deleted) — clear the pending deep link
                // so we stop retrying, rather than leaving it dangling.
                navigator.articleIdToOpen = nil
            }
        }
    }
}

// MARK: – Marquee text (horizontal ticker for long titles)

private struct MarqueeWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// Zeigt kurzen Text statisch; ist der Text breiter als der Container, scrollt er
/// wie ein Ticker kontinuierlich von rechts nach links und wiederholt sich nahtlos.
private struct MarqueeText: View {
    let text: String
    let font: Font

    @State private var offset:          CGFloat = 0
    @State private var textWidth:       CGFloat = 0
    @State private var containerWidth:  CGFloat = 0

    /// Punkte pro Sekunde (Scrollgeschwindigkeit)
    private let speed:   CGFloat = 38
    /// Lücke zwischen den beiden Kopien des Textes
    private let spacing: CGFloat = 48

    private var needsScroll: Bool { textWidth > containerWidth && containerWidth > 0 }
    private var cycleDuration: Double { Double(textWidth + spacing) / Double(speed) }

    var body: some View {
        ZStack(alignment: .leading) {
            if needsScroll {
                // Zwei Kopien nebeneinander für nahtlosen Loop
                HStack(spacing: spacing) {
                    Text(text).fixedSize().lineLimit(1)
                    Text(text).fixedSize().lineLimit(1)
                }
                .font(font)
                .offset(x: offset)
            } else {
                Text(text).font(font).lineLimit(1)
            }
        }
        .clipped()
        // GeometryReader im Hintergrund: liest Breite, ohne die Höhe zu beeinflussen
        .background(GeometryReader { geo in
            Color.clear
                .onAppear { containerWidth = geo.size.width }
                .onChange(of: geo.size.width) { _, w in containerWidth = w }
        })
        // Unsichtbarer Text zum Messen der echten Textbreite
        .background(
            Text(text).font(font).fixedSize().lineLimit(1).hidden()
                .background(GeometryReader { g in
                    Color.clear.preference(key: MarqueeWidthKey.self, value: g.size.width)
                })
        )
        .onPreferenceChange(MarqueeWidthKey.self) { textWidth = $0 }
        // Task auf ZStack-Ebene: startet neu wenn Text oder Scroll-Bedarf sich ändern
        .task(id: "\(text)|\(needsScroll)") {
            offset = 0
            guard needsScroll else { return }
            // Kurze Pause bevor das Scrollen beginnt
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            while !Task.isCancelled {
                withAnimation(.linear(duration: cycleDuration)) {
                    offset = -(textWidth + spacing)
                }
                try? await Task.sleep(nanoseconds: UInt64(cycleDuration * 1_000_000_000))
                guard !Task.isCancelled else { break }
                // Sofort zurücksetzen, dann kurz pausieren
                offset = 0
                try? await Task.sleep(nanoseconds: 800_000_000)
            }
        }
    }
}

// MARK: – Undo toast

/// Brief confirmation banner that slides in from the top after a shake-to-undo.
private struct UndoToast: View {
    let message: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.uturn.backward.circle.fill")
                .font(.title3)
                .foregroundStyle(.white)
            Text(message)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .toastBackground()
    }
}

/// Gemeinsamer Hintergrund für UndoToast/ArchiveToast. Bewusst fest dunkel statt
/// `Color(.label)`: das ist im Dark Mode fast weiß, der weiße Text darauf war
/// unlesbar (besonders über Kartenbildern). Die feine helle Kontur trennt die
/// Kapsel im Dark Mode vom schwarzen Hintergrund.
private extension View {
    func toastBackground() -> some View {
        self
            .background(Color(white: 0.14).opacity(0.94), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.25), radius: 8, y: 4)
    }
}

// MARK: – Archive toast

/// Confirmation banner after archiving/unarchiving — same style as UndoToast,
/// plus an inline undo button (more discoverable than shake-to-undo).
private struct ArchiveToast: View {
    let message: String
    let onUndo: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "archivebox.fill")
                .font(.title3)
                .foregroundStyle(.white)
            Text(message)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white)
            Button(action: onUndo) {
                Text(L("articleList.archiveToast.undoButton"))
                    .font(.subheadline.weight(.semibold))
                    .underline()
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .toastBackground()
    }
}
