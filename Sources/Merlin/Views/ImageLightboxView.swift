import SwiftUI
import VisionKit

// MARK: – State passed from ArticleReaderView

struct LightboxState: Identifiable {
    let id = UUID()
    let initialIndex: Int
    let imageURLs: [String]
    /// Bildunterschrift je Bild (parallel zu `imageURLs`, leer = keine).
    var captions: [String] = []
}

// MARK: – Full-screen image viewer

struct ImageLightboxView: View {

    let state: LightboxState
    let onDismiss: () -> Void

    private static let multiplier = 50
    private var totalPages: Int { state.imageURLs.count * Self.multiplier * 2 }

    @State private var scrollPage:   Int?
    private var currentPage: Int {
        scrollPage ?? state.initialIndex + state.imageURLs.count * Self.multiplier
    }
    @State private var dragOffset:   CGFloat = 0
    /// Tracks whether the currently visible page is zoomed in, so the dismiss
    /// gesture can be blocked while the image is zoomed. Only updated when the
    /// zoomed/not-zoomed boundary is actually crossed — not on every pinch delta —
    /// to avoid flooding this view with re-renders during a live pinch gesture.
    @State private var isZoomed: Bool = false

    /// Live-Text-Modus: das sichtbare Bild mit markierbarem Text (VisionKit)
    /// statt des zoombaren Bildes; Zoom und Wischen zum Schließen ruhen solange.
    @State private var liveText: (image: UIImage, analysis: ImageAnalysis)?
    @State private var liveTextLoading = false
    @State private var liveTextMessage: String?

    /// Lange Bildunterschriften sind gekürzt; Antippen zeigt sie ganz.
    @State private var captionExpanded = false
    /// Antippen des Bildes blendet Bildunterschrift, Zähler und Live-Text-Knopf
    /// aus und wieder ein.
    @State private var controlsHidden = false
    /// Größe der eingepassten Bilder je URL, für die Position der Unterschrift.
    @State private var imageSizes: [String: CGSize] = [:]

    init(state: LightboxState, onDismiss: @escaping () -> Void) {
        self.state     = state
        self.onDismiss = onDismiss
        _scrollPage    = State(initialValue: state.initialIndex
                                           + state.imageURLs.count * Self.multiplier)
    }

    private var visibleIndex: Int { currentPage % state.imageURLs.count }

    private var visibleCaption: String {
        state.captions.indices.contains(visibleIndex) ? state.captions[visibleIndex] : ""
    }

    private var backdropOpacity: Double {
        isZoomed ? 1.0 : max(0.15, 1.0 - Double(abs(dragOffset)) / 320)
    }

    var body: some View {
        ZStack {
            // ── Backdrop ─────────────────────────────────────────────────────
            Color.black
                .ignoresSafeArea()
                .opacity(backdropOpacity)

            // ── Horizontal image pager ────────────────────────────────────────
            // Paging-ScrollView statt TabView: deren Seiten halten sich auch mit
            // ignoresSafeArea an die Safe Area (schwarze Ränder im Querformat).
            GeometryReader { geo in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 0) {
                        ForEach(0 ..< totalPages, id: \.self) { page in
                            ZoomableImageView(
                                urlString: state.imageURLs[page % state.imageURLs.count],
                                onZoomChange: { zoomed in
                                    // Only track zoom state for the visible page
                                    if page == currentPage { isZoomed = zoomed }
                                },
                                onImageSize: { size in
                                    imageSizes[state.imageURLs[page % state.imageURLs.count]] = size
                                },
                                onTap: { controlsHidden.toggle() }
                            )
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipped()
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: $scrollPage)
                .scrollIndicators(.hidden)
                // While zoomed, horizontal swipes pan the image instead of changing pages.
                .scrollDisabled(isZoomed)
            }
            .ignoresSafeArea()
            .offset(y: dragOffset)
            .scaleEffect(isZoomed ? 1.0 : max(0.88, 1.0 - abs(dragOffset) / 1_200))
            .animation(.interactiveSpring(), value: dragOffset)
            // Reset tracked zoom state whenever the user swipes to a new page
            .onChange(of: currentPage) {
                isZoomed = false
                liveText = nil
                captionExpanded = false
            }

            // ── Caption (unter den Knöpfen, damit diese antippbar bleiben) ───
            if !visibleCaption.isEmpty && liveText == nil {
                let shown = !controlsHidden && !isZoomed && liveTextMessage == nil
                LightboxCaption(
                    text: visibleCaption,
                    imageHeight: imageSizes[state.imageURLs[visibleIndex]]?.height,
                    hasCounter: state.imageURLs.count > 1,
                    expanded: $captionExpanded
                )
                .offset(y: dragOffset)
                .opacity(shown ? backdropOpacity : 0)
                .allowsHitTesting(shown)
                .animation(.easeInOut(duration: 0.25), value: shown)
            }

            if let liveText {
                Color.black.ignoresSafeArea()
                LiveTextImageView(image: liveText.image, analysis: liveText.analysis)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .ignoresSafeArea()

                // ── Live Text beenden (oben links), zurück zum normalen Bild ──
                VStack {
                    HStack {
                        Button { self.liveText = nil } label: {
                            Text(L("lightbox.liveTextDone"))
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .background(Color.white, in: Capsule())
                                .shadow(color: .black.opacity(0.4), radius: 4)
                        }
                        .padding(.top, 56)
                        .padding(.leading, 20)
                        Spacer()
                    }
                    Spacer()
                }
            }

            // ── X button ─────────────────────────────────────────────────────
            VStack {
                HStack {
                    Spacer()
                    Button { dismissAnimated(upward: false) } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, Color.white.opacity(0.25))
                            .shadow(color: .black.opacity(0.4), radius: 4)
                    }
                    .padding(.top, 56)
                    .padding(.trailing, 20)
                }
                Spacer()
            }

            // ── Live Text (unten rechts, wie in Fotos) ───────────────────────
            if ImageAnalyzer.isSupported {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Button { toggleLiveText() } label: {
                            Group {
                                if liveTextLoading {
                                    ProgressView().tint(.white)
                                } else {
                                    Image(systemName: "text.viewfinder")
                                        .font(.title2)
                                        .foregroundStyle(liveText != nil ? Color.black : Color.white)
                                }
                            }
                            .frame(width: 44, height: 44)
                            .background(liveText != nil ? Color.white : Color.white.opacity(0.2), in: Circle())
                        }
                        .accessibilityLabel(L("lightbox.liveText"))
                        .padding(.trailing, 20)
                        .padding(.bottom, 24)
                    }
                }
                .opacity(controlsHidden ? 0 : 1)
                .allowsHitTesting(!controlsHidden)
                .animation(.easeInOut(duration: 0.25), value: controlsHidden)
            }

            if let liveTextMessage {
                VStack {
                    Spacer()
                    Text(liveTextMessage)
                        .font(.footnote)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.black.opacity(0.6), in: Capsule())
                        .padding(.bottom, 84)
                }
                .transition(.opacity)
            }

            // ── Page counter ─────────────────────────────────────────────────
            if state.imageURLs.count > 1 && liveText == nil {
                VStack {
                    Spacer()
                    Text("\(visibleIndex + 1) / \(state.imageURLs.count)")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.7))
                        .padding(.bottom, 28)
                }
                .opacity(controlsHidden ? 0 : 1)
                .allowsHitTesting(false)
                .animation(.easeInOut(duration: 0.25), value: controlsHidden)
            }
        }
        // Vertical drag → dismiss; blocked while image is zoomed
        .simultaneousGesture(
            DragGesture(minimumDistance: 12)
                .onChanged { v in
                    guard !isZoomed, liveText == nil else { return }
                    guard abs(v.translation.height) > abs(v.translation.width) else { return }
                    dragOffset = v.translation.height
                }
                .onEnded { v in
                    guard !isZoomed, liveText == nil else { return }
                    guard abs(v.translation.height) > abs(v.translation.width) else {
                        withAnimation(.spring(response: 0.3)) { dragOffset = 0 }
                        return
                    }
                    let far  = abs(v.translation.height) > 90
                    let fast = abs(v.predictedEndTranslation.height) > 260
                    if far || fast {
                        dismissAnimated(upward: v.translation.height < 0)
                    } else {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) {
                            dragOffset = 0
                        }
                    }
                }
        )
    }

    // MARK: – Live Text

    private func toggleLiveText() {
        if liveText != nil {
            liveText = nil
            return
        }
        guard !liveTextLoading else { return }
        liveTextLoading = true
        let urlString = state.imageURLs[visibleIndex]
        Task {
            defer { liveTextLoading = false }
            do {
                let (image, analysis) = try await LiveTextLoader.load(urlString)
                liveText = (image, analysis)
            } catch LiveTextLoader.Failure.noText {
                showLiveTextMessage(L("lightbox.liveTextNone"))
            } catch {
                showLiveTextMessage(L("lightbox.liveTextFailed"))
            }
        }
    }

    private func showLiveTextMessage(_ message: String) {
        withAnimation { liveTextMessage = message }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            withAnimation { liveTextMessage = nil }
        }
    }

    // MARK: – Dismiss

    private func dismissAnimated(upward: Bool) {
        let target: CGFloat = upward ? -700 : 700
        withAnimation(.spring(response: 0.28, dampingFraction: 0.9)) {
            dragOffset = target
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
            onDismiss()
        }
    }
}

// MARK: – Caption

/// Hochformat: direkt unter dem Bild (reicht der Platz nicht, unten über dem Bild).
/// Querformat: ganz unten, zentriert.
private struct LightboxCaption: View {

    let text: String
    let imageHeight: CGFloat?
    let hasCounter: Bool
    @Binding var expanded: Bool

    @State private var height: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let landscape = geo.size.width > geo.size.height
            if let top = textTop(in: geo.size) {
                ZStack(alignment: .top) {
                    // Verlauf von knapp über der Textoberkante bis zur Unterkante.
                    LinearGradient(colors: [.clear, .black.opacity(0.85)],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: max(0, geo.size.height - top + 24))
                        .offset(y: top - 24)
                        .allowsHitTesting(false)

                    Text(text)
                        .font(.footnote)
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.8), radius: 2)
                        .lineLimit(expanded ? nil : 4)
                        .multilineTextAlignment(landscape ? .center : .leading)
                        .frame(maxWidth: .infinity, alignment: landscape ? .center : .leading)
                        // Quer: Platz für den Live-Text-Knopf rechts, links gleich viel.
                        .padding(.horizontal, landscape ? 100 : 24)
                        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height = $0 }
                        .contentShape(Rectangle())
                        .onTapGesture { expanded.toggle() }
                        .offset(y: top)
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            }
        }
        .ignoresSafeArea()
    }

    private func textTop(in size: CGSize) -> CGFloat? {
        if size.width > size.height {
            return max(0, size.height - height - (hasCounter ? 76 : 20))
        }
        guard let imageHeight else { return nil }
        // Unterkante des mittig eingepassten Bildes, aber über Zähler und Knopf.
        let below = (size.height + imageHeight) / 2 + 12
        let lowest = size.height - 110 - height
        return max(0, min(below, lowest))
    }
}

// MARK: – Zoomable image cell

private struct ZoomableImageView: View {

    let urlString: String
    var onZoomChange: (Bool) -> Void = { _ in }
    var onImageSize: (CGSize) -> Void = { _ in }
    var onTap: () -> Void = {}

    /// Scale committed after each gesture ends.
    @State private var committedScale: CGFloat = 1.0
    /// Live magnification during an active pinch — bypasses the normal
    /// SwiftUI state pipeline for frame-rate-accurate updates.
    @GestureState private var pinchDelta: CGFloat = 1.0

    /// Live drag translation during an active pan.
    @GestureState private var panDelta: CGSize = .zero
    /// Pan offset committed after each drag ends.
    @State private var committedOffset: CGSize = .zero

    /// Last zoomed/not-zoomed state reported to the parent, so it's only
    /// notified when the boundary is actually crossed rather than on every
    /// pinch delta — that used to fire a parent re-render on every frame of
    /// a live pinch, which is what made zooming back out feel choppy.
    @State private var reportedZoomed = false

    /// Eingepasste Bildgröße und Größe der Seite, um das Verschieben zu begrenzen.
    @State private var imageSize: CGSize = .zero
    @State private var pageSize: CGSize = .zero

    private let maxScale: CGFloat = 5.0

    /// Effective scale applied to the image every frame. Kept free of side
    /// effects since it's evaluated during view body computation.
    private var liveScale: CGFloat {
        max(1.0, min(maxScale, committedScale * pinchDelta))
    }
    /// Effective offset applied to the image every frame.
    private var liveOffset: CGSize {
        guard liveScale > 1.05 else { return .zero }
        return clamped(CGSize(
            width:  committedOffset.width  + panDelta.width,
            height: committedOffset.height + panDelta.height
        ), scale: liveScale)
    }

    /// Das vergrößerte Bild bleibt bildschirmfüllend: seine Kanten lassen sich
    /// höchstens bis an den Rand ziehen, kleinere Seiten bleiben mittig.
    private func clamped(_ offset: CGSize, scale: CGFloat) -> CGSize {
        let maxX = max(0, (imageSize.width  * scale - pageSize.width)  / 2)
        let maxY = max(0, (imageSize.height * scale - pageSize.height) / 2)
        return CGSize(
            width:  min(maxX, max(-maxX, offset.width)),
            height: min(maxY, max(-maxY, offset.height))
        )
    }

    var body: some View {
        if let url = URL(string: urlString) {
            AsyncImage(url: url) { phase in
                switch phase {
                case .empty:
                    ProgressView()
                        .tint(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                case .success(let img):
                    img
                        .resizable()
                        .scaledToFit()
                        .onGeometryChange(for: CGSize.self, of: { $0.size }) { size in
                            imageSize = size
                            onImageSize(size)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .onGeometryChange(for: CGSize.self, of: { $0.size }) { size in
                            pageSize = size
                            committedOffset = clamped(committedOffset, scale: committedScale)
                        }
                        .scaleEffect(liveScale)
                        .offset(liveOffset)
                        // Pinch to zoom — @GestureState drives liveScale directly,
                        // no intermediate @State update per frame.
                        .gesture(
                            MagnificationGesture()
                                .updating($pinchDelta) { value, state, _ in
                                    state = value
                                }
                                .onChanged { value in
                                    reportZoom(committedScale * value)
                                }
                                .onEnded { value in
                                    let next = max(1.0, min(maxScale, committedScale * value))
                                    if next < 1.05 {
                                        withAnimation(.spring(response: 0.3)) { resetZoom() }
                                    } else {
                                        committedScale = next
                                        committedOffset = clamped(committedOffset, scale: next)
                                        reportZoom(next)
                                    }
                                }
                        )
                        // Drag to pan (only when zoomed)
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 5)
                                .updating($panDelta) { value, state, _ in
                                    guard committedScale > 1.05 else { return }
                                    state = value.translation
                                }
                                .onEnded { value in
                                    guard committedScale > 1.05 else { return }
                                    committedOffset = clamped(CGSize(
                                        width:  committedOffset.width  + value.translation.width,
                                        height: committedOffset.height + value.translation.height
                                    ), scale: committedScale)
                                },
                            // Erst gezoomt aktiv, sonst bremst die Geste das Blättern.
                            including: committedScale > 1.05 ? .all : .subviews
                        )
                        // Double-tap: toggle between 2.5× and reset
                        .onTapGesture(count: 2) {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                if committedScale > 1.05 {
                                    resetZoom()
                                } else {
                                    committedScale = 2.5
                                    reportZoom(2.5)
                                }
                            }
                        }
                        // Einfacher Tipp (nach dem Doppeltipp deklariert, wartet auf ihn)
                        .onTapGesture { onTap() }

                case .failure:
                    Image(systemName: "photo.slash")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                @unknown default:
                    EmptyView()
                }
            }
        }
    }

    private func resetZoom() {
        committedScale  = 1.0
        committedOffset = .zero
        reportZoom(1.0)
    }

    /// Notifies the parent only when the zoomed/not-zoomed boundary changes.
    private func reportZoom(_ scale: CGFloat) {
        let zoomed = scale > 1.05
        guard zoomed != reportedZoomed else { return }
        reportedZoomed = zoomed
        onZoomChange(zoomed)
    }
}
