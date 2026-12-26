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
                    VStack(spacing: 8) {
                        Button { dismissAnimated(upward: false) } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.title)
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, Color.white.opacity(0.25))
                                .shadow(color: .black.opacity(0.4), radius: 4)
                        }

                        // ── Bildzähler (mittig unter dem X) ──────────────────
                        if state.imageURLs.count > 1 && liveText == nil {
                            Text("\(visibleIndex + 1) / \(state.imageURLs.count)")
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(.white.opacity(0.7))
                                .shadow(color: .black.opacity(0.8), radius: 2)
                                // Breiter als der Knopf, ohne ihn zu verschieben.
                                .fixedSize()
                                .frame(width: 34)
                                .opacity(controlsHidden ? 0 : 1)
                                .animation(.easeInOut(duration: 0.25), value: controlsHidden)
                        }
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
            return max(0, size.height - height - 20)
        }
        guard let imageHeight else { return nil }
        // Unterkante des mittig eingepassten Bildes, aber über dem Live-Text-Knopf.
        let below = (size.height + imageHeight) / 2 + 12
        let lowest = size.height - 110 - height
        return max(0, min(below, lowest))
    }
}

// MARK: – Zoomable image cell

/// Lädt das Bild und zeigt es in einer zoombaren `UIScrollView`. Bewusst ohne
/// SwiftUI-Gesten: die nahmen der umgebenden Seiten-ScrollView das Wischen weg.
private struct ZoomableImageView: View {

    let urlString: String
    var onZoomChange: (Bool) -> Void = { _ in }
    var onImageSize: (CGSize) -> Void = { _ in }
    var onTap: () -> Void = {}

    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                ZoomingScrollView(image: image,
                                  onZoomChange: onZoomChange,
                                  onImageSize: onImageSize,
                                  onTap: onTap)
            } else if failed {
                Image(systemName: "photo.slash")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
            } else {
                ProgressView()
                    .tint(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: urlString) { await load() }
    }

    private func load() async {
        guard image == nil else { return }
        guard let url = URL(string: urlString),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let loaded = UIImage(data: data) else {
            failed = !Task.isCancelled
            return
        }
        image = loaded
    }
}

/// Pinch-Zoom, Verschieben (bis zu den Bildrändern) und Doppeltipp übernimmt
/// `UIScrollView` selbst.
private struct ZoomingScrollView: UIViewRepresentable {

    let image: UIImage
    let onZoomChange: (Bool) -> Void
    let onImageSize: (CGSize) -> Void
    let onTap: () -> Void

    func makeUIView(context: Context) -> ZoomView { ZoomView(image: image) }

    func updateUIView(_ view: ZoomView, context: Context) {
        view.onZoomChange = onZoomChange
        view.onImageSize = onImageSize
        view.onTap = onTap
    }

    /// Nimmt immer den angebotenen Platz, nie die Bildgröße.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: ZoomView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }

    final class ZoomView: UIScrollView, UIScrollViewDelegate {

        var onZoomChange: (Bool) -> Void = { _ in }
        var onImageSize: (CGSize) -> Void = { _ in }
        var onTap: () -> Void = {}

        private let imageView: UIImageView
        private var laidOutSize: CGSize = .zero
        private var zoomed = false

        init(image: UIImage) {
            imageView = UIImageView(image: image)
            super.init(frame: .zero)
            delegate = self
            maximumZoomScale = 5
            showsHorizontalScrollIndicator = false
            showsVerticalScrollIndicator = false
            contentInsetAdjustmentBehavior = .never
            // Ungezoomt gehört das Wischen der Seiten-ScrollView dahinter.
            isScrollEnabled = false
            addSubview(imageView)

            let double = UITapGestureRecognizer(target: self, action: #selector(doubleTapped))
            double.numberOfTapsRequired = 2
            addGestureRecognizer(double)
            let single = UITapGestureRecognizer(target: self, action: #selector(singleTapped))
            single.require(toFail: double)
            addGestureRecognizer(single)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        /// Neue Größe (erstes Layout, Drehen): Bild neu einpassen.
        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.size != laidOutSize, bounds.width > 0, bounds.height > 0,
                  let size = imageView.image?.size, size.width > 0, size.height > 0 else { return }
            laidOutSize = bounds.size
            zoomScale = 1
            let scale = min(bounds.width / size.width, bounds.height / size.height)
            let fitted = CGSize(width: size.width * scale, height: size.height * scale)
            imageView.frame = CGRect(origin: .zero, size: fitted)
            contentSize = fitted
            center()
            contentOffset = CGPoint(x: -contentInset.left, y: -contentInset.top)
            report()
            // Nicht während des SwiftUI-Layouts dessen Zustand ändern.
            DispatchQueue.main.async { [weak self] in self?.onImageSize(fitted) }
        }

        /// Seiten, die kleiner als der Bildschirm sind, bleiben mittig.
        private func center() {
            let x = max(0, (bounds.width - contentSize.width) / 2)
            let y = max(0, (bounds.height - contentSize.height) / 2)
            contentInset = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
        }

        private func report() {
            let now = zoomScale > 1.05
            isScrollEnabled = now
            guard now != zoomed else { return }
            zoomed = now
            DispatchQueue.main.async { [weak self] in self?.onZoomChange(now) }
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            center()
            report()
        }

        @objc private func singleTapped() { onTap() }

        @objc private func doubleTapped(_ tap: UITapGestureRecognizer) {
            if zoomScale > 1.05 {
                setZoomScale(1, animated: true)
            } else {
                let point = tap.location(in: imageView)
                let size = CGSize(width: bounds.width / 2.5, height: bounds.height / 2.5)
                zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2,
                                width: size.width, height: size.height), animated: true)
            }
        }
    }
}
