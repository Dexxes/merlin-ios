import SwiftUI

// MARK: - Anchor Preference Key
// Demo views report their global CGRect under a string key.
// The tour overlay reads these to position the spotlight cutout.

struct TourAnchorKey: PreferenceKey {
    typealias Value = [String: CGRect]
    static let defaultValue = Value()
    static func reduce(value: inout Value, nextValue: () -> Value) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    /// Reports this view's global frame under `key` so the tour can spotlight it.
    func tourAnchor(_ key: String) -> some View {
        background(GeometryReader { geo in
            Color.clear.preference(key: TourAnchorKey.self,
                                   value: [key: geo.frame(in: .global)])
        })
    }
}

// MARK: - Step model

private enum TourPhase: Equatable {
    case list        // actual app shows through dim
    case leftFlyout  // demo left flyout rendered
    case cardSwipe   // demo list row swiped right to reveal share
    case reader      // demo article reader + reader menu rendered
    case highlights  // demo reader + highlighted text + color toolbar
}

private struct TourStep {
    let systemImage: String
    let title: String
    let body: String
    let phase: TourPhase
    /// Anchor key for spotlight cutout. "plusButton" uses computed geometry.
    let anchorKey: String?
    /// Zeigt in der Karte die Auswahl der Akzentfarbe.
    var showsAccentPicker: Bool = false
    /// Frage nach dem Bibliotheksausweis (entfällt ohne Liste vom Server).
    var showsGeniosChooser: Bool = false
    /// Nur in der Listenansicht zeigen (Wischgesten gibt es nur dort).
    var isListViewOnly: Bool = false
    /// Karte oben statt unten zeigen, wenn das Hervorgehobene unten liegt.
    var cardOnTop: Bool = false
    /// Löschfrist-Schritt (entfällt ohne Löschfrist auf dem Server).
    var isRetention: Bool = false
    /// Zeigt in der Karte die anderen Merlin-Apps (Web, Thunderbird, …).
    var showsCrossPromo: Bool = false
}

/// Text des Löschfrist-Schritts hängt von den Fristen des Servers ab
/// (`RetentionStore.summaryText`), deshalb werden die Schritte pro Anzeige gebaut.
/// Teilen per Wischen gibt es nur in der Listenansicht, Karten haben keine Wischgesten.
/// Den Löschfrist-Schritt gibt es nicht mit dem merlin-standalone-server: der
/// kennt keine Löschfrist, der Schritt verspräche eine Einstellung, die fehlt.
private func makeTourSteps(retentionBody: String, isCardView: Bool,
                           showRetention: Bool, showGenios: Bool) -> [TourStep] { [
    TourStep(systemImage: "hand.wave",
             title: L("onboarding.step1.title"),
             body: L("onboarding.step1.body"),
             phase: .list, anchorKey: nil),

    TourStep(systemImage: "plus.circle",
             title: L("onboarding.step2.title"),
             body: L("onboarding.step2.body"),
             phase: .list, anchorKey: "plusButton"),

    TourStep(systemImage: "circle.grid.2x1",
             title: L("onboarding.cardControls.title"),
             body: L("onboarding.cardControls.body"),
             phase: .list, anchorKey: nil),

    TourStep(systemImage: "square.and.arrow.up",
             title: L("onboarding.step6.title"),
             body: L("onboarding.step6.body"),
             phase: .cardSwipe, anchorKey: "cardShareArea", isListViewOnly: true),

    TourStep(systemImage: "ellipsis.circle",
             title: L("onboarding.step7.title"),
             body: L("onboarding.step7.body"),
             phase: .reader, anchorKey: "readerMenu"),

    TourStep(systemImage: "textformat.size",
             title: L("onboarding.step8.title"),
             body: L("onboarding.step8.body"),
             phase: .reader, anchorKey: "menuAppearance"),

    TourStep(systemImage: "tag",
             title: L("onboarding.step9.title"),
             body: L("onboarding.step9.body"),
             phase: .reader, anchorKey: "menuTags"),

    TourStep(systemImage: "bell",
             title: L("onboarding.step10.title"),
             body: L("onboarding.step10.body"),
             phase: .reader, anchorKey: "menuReminders"),

    TourStep(systemImage: "exclamationmark.bubble",
             title: L("onboarding.step11.title"),
             body: L("onboarding.step11.bodyShare"),
             phase: .reader, anchorKey: "dockShare"),

    TourStep(systemImage: "scroll",
             title: L("onboarding.bottomBar.title"),
             body: L("onboarding.bottomBar.body"),
             phase: .reader, anchorKey: "readerBottomBar", cardOnTop: true),

    TourStep(systemImage: "highlighter",
             title: L("onboarding.step12.title"),
             body: L("onboarding.step12.body"),
             phase: .highlights, anchorKey: "highlightToolbar"),

    TourStep(systemImage: "clock.arrow.circlepath",
             title: L("onboarding.retention.title"),
             body: retentionBody,
             phase: .list, anchorKey: nil, isRetention: true),

    TourStep(systemImage: "arrow.uturn.backward",
             title: L("onboarding.step13.title"),
             body: L("onboarding.step13.body"),
             phase: .list, anchorKey: nil),

    TourStep(systemImage: "laptopcomputer.and.iphone",
             title: L("onboarding.crossPromo.title"),
             body: L("onboarding.crossPromo.body"),
             phase: .list, anchorKey: nil,
             showsCrossPromo: true),

    TourStep(systemImage: "paintpalette",
             title: L("onboarding.accentColor.title"),
             body: L("onboarding.accentColor.body"),
             phase: .list, anchorKey: nil,
             showsAccentPicker: true),

    TourStep(systemImage: "building.columns",
             title: L("onboarding.genios.title"),
             body: L("genios.hint"),
             phase: .list, anchorKey: nil,
             showsGeniosChooser: true),
].filter {
    !(isCardView && $0.isListViewOnly) && (showRetention || !$0.isRetention)
        && (showGenios || !$0.showsGeniosChooser)
} }

/// Store-Seiten der anderen Merlin-Apps für den Tour-Schritt „Merlin entfaltet sich
/// im Zusammenspiel“ und die Einstellungen (`MerlinAppsView`). Nur, was es öffentlich gibt: Chrome ist unveröffentlicht.
/// Android wird hier bewusst nicht genannt (App Review Guideline 2.3.10).
/// Der AMO-Link hat keine Sprache im Pfad, AMO wählt sie selbst.
enum MerlinPlatformLinks {
    static let firefox = URL(string: "https://addons.mozilla.org/firefox/addon/merlin-leseliste/")!
    static let edge = URL(string: "https://microsoftedge.microsoft.com/addons/detail/merlin-leseliste/lmjhhgkmajnifnbjpoadmholldfafhjg")!
    static let thunderbird = URL(string: "https://addons.thunderbird.net/thunderbird/addon/merlin/")!

    /// Web-Oberfläche auf dem angemeldeten Server: bei Nextcloud die App unter
    /// `/index.php/apps/merlin/`, beim Standalone-Server die Startseite.
    static var web: URL? {
        let base = CredentialsStore.shared.nextcloudUrl
        guard !base.isEmpty else { return nil }
        let path = CredentialsStore.shared.supportsNextcloudOnlyFeatures ? "/index.php/apps/merlin/" : "/"
        return URL(string: base + path)
    }
}

/// Vorschläge für die Akzentfarbe im Tour-Schritt; der Standard
/// (`#FF3B30`) steht vorn. Jede andere Farbe gibt es über den ColorPicker.
private let accentColorPresets = ["#FF3B30", "#FF9500", "#34C759", "#007AFF", "#AF52DE", "#FF2D55"]

// MARK: - Spotlight cutout shape

private struct SpotlightMask: Shape {
    var rect: CGRect
    var radius: CGFloat = 16

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>,
                                       AnimatablePair<CGFloat, CGFloat>> {
        get { .init(.init(rect.minX, rect.minY), .init(rect.width, rect.height)) }
        set {
            rect = CGRect(x: newValue.first.first,  y: newValue.first.second,
                          width: newValue.second.first, height: newValue.second.second)
        }
    }

    func path(in bounds: CGRect) -> Path {
        let insetRect = rect.insetBy(dx: -10, dy: -10)
        // Clamp radius so a large value (e.g. 999) produces a perfect circle.
        let r = min(radius, min(insetRect.width, insetRect.height) / 2)
        var p = Path()
        p.addRect(bounds)
        p.addRoundedRect(
            in: insetRect,
            cornerRadii: .init(topLeading: r, bottomLeading: r,
                               bottomTrailing: r, topTrailing: r))
        return p
    }
}

// MARK: - Demo: Left Flyout

private struct DemoLeftFlyout: View {
    var animated: Bool = true
    @State private var slideOffset: CGFloat

    init(animated: Bool = true) {
        self.animated = animated
        self._slideOffset = State(initialValue: 0)
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(height: 54)
                Picker(L("navigationMenu.mediaTypePicker"), selection: .constant(0)) {
                    Text(L("navigationMenu.tab.text")).tag(0)
                    Text(L("navigationMenu.tab.video")).tag(1)
                    Text(L("navigationMenu.tab.audio")).tag(2)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .allowsHitTesting(false)
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 6)
                flyoutRow(icon: "book.pages",        label: L("articleList.filter.continueReading"))
                flyoutRow(icon: "tray.full",         label: L("onboarding.demo.leftFlyout.unread"),  tint: .accentColor)
                flyoutRow(icon: "star",              label: L("onboarding.demo.leftFlyout.favorites"))
                flyoutRow(icon: "archivebox",        label: L("onboarding.demo.leftFlyout.archive"))
                menuDivider
                flyoutRow(icon: "tag",               label: L("onboarding.demo.leftFlyout.tags"))
                menuDivider
                flyoutRow(icon: "rectangle.grid.1x2",label: L("onboarding.demo.leftFlyout.cardView"))
                    .tourAnchor("menuViewToggle")
                menuDivider
                flyoutRow(icon: "bell",              label: L("onboarding.demo.leftFlyout.reminders"))
                flyoutRow(icon: "gearshape",         label: L("onboarding.demo.leftFlyout.settings"))
                flyoutRow(icon: "questionmark.circle", label: L("navigationMenu.appTour"))
                Spacer()
            }
            .frame(width: 300)
            .background(Color(.systemBackground))
            .overlay(alignment: .trailing) { Color(.separator).frame(width: 0.5) }
            .tourAnchor("leftFlyout")
            .offset(x: slideOffset)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .ignoresSafeArea()
        .task {
            // Start visible (slideOffset = 0) so the anchor rect is correct immediately
            // and the dim layer never flashes full-black. Then loop: pause → slide out → slide back in.
            guard animated else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2.5))
                withAnimation(.spring(response: 0.42, dampingFraction: 0.9)) {
                    slideOffset = -300
                }
                try? await Task.sleep(for: .seconds(0.8))
                withAnimation(.spring(response: 0.52, dampingFraction: 0.84)) {
                    slideOffset = 0
                }
            }
        }
    }

    @ViewBuilder
    private func flyoutRow(icon: String, label: String, tint: Color? = nil) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundStyle(tint ?? .primary)
                .frame(width: 24, alignment: .center)
            Text(label).font(.body).foregroundStyle(tint ?? .primary)
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var menuDivider: some View {
        Divider().padding(.horizontal, 20).padding(.vertical, 3)
    }
}

// MARK: - Demo: Hero image

/// Titelbild des Beispielartikels: gezeichnete Flusslandschaft am Morgen mit
/// einem Fischotter im Wasser. Ohne Bilddatei, damit die Tour keine Fotorechte
/// braucht und in jeder Größe scharf bleibt (Listen-Vorschau und Reader).
private struct DemoHeroImage: View {
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height

            // Himmel
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .linearGradient(
                        Gradient(colors: [Color(red: 0.55, green: 0.72, blue: 0.88),
                                          Color(red: 0.98, green: 0.84, blue: 0.68)]),
                        startPoint: .zero, endPoint: CGPoint(x: 0, y: h * 0.55)))

            // Sonne
            ctx.fill(Path(ellipseIn: CGRect(x: w * 0.70, y: h * 0.12, width: h * 0.22, height: h * 0.22)),
                     with: .color(Color(red: 1.0, green: 0.93, blue: 0.70)))

            // Hügel und Uferwald im Hintergrund
            ctx.fill(wave(w: w, h: h, baseY: 0.46, amp: 0.06, freq: 1.3, phase: 0.4),
                     with: .color(Color(red: 0.40, green: 0.55, blue: 0.52)))
            ctx.fill(wave(w: w, h: h, baseY: 0.54, amp: 0.035, freq: 3.1, phase: 1.2),
                     with: .color(Color(red: 0.24, green: 0.42, blue: 0.33)))

            // Fluss
            ctx.fill(Path(CGRect(x: 0, y: h * 0.60, width: w, height: h * 0.40)),
                     with: .linearGradient(
                        Gradient(colors: [Color(red: 0.36, green: 0.58, blue: 0.70),
                                          Color(red: 0.16, green: 0.34, blue: 0.48)]),
                        startPoint: CGPoint(x: 0, y: h * 0.60), endPoint: CGPoint(x: 0, y: h)))

            // Lichtreflexe auf dem Wasser
            let lineWidth = max(1, h * 0.012)
            for (y, x0, len) in [(0.66, 0.62, 0.22), (0.86, 0.66, 0.20), (0.93, 0.24, 0.18)] {
                var line = Path()
                line.move(to: CGPoint(x: w * x0, y: h * y))
                line.addLine(to: CGPoint(x: w * (x0 + len), y: h * y))
                ctx.stroke(line, with: .color(.white.opacity(0.35)),
                           style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            }

            // Fischotter: flacher Kopf und Rücken knapp über dem Wasser, Bugwelle dahinter
            let cx = w * 0.50, cy = h * 0.74, r = h * 0.07
            var wake = Path()
            wake.move(to: CGPoint(x: cx - r * 3.3, y: cy + r * 0.5))
            wake.addLine(to: CGPoint(x: cx - r * 6.6, y: cy - r * 0.2))
            wake.move(to: CGPoint(x: cx - r * 3.3, y: cy + r * 0.7))
            wake.addLine(to: CGPoint(x: cx - r * 6.2, y: cy + r * 1.8))
            ctx.stroke(wake, with: .color(.white.opacity(0.55)),
                       style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))

            func oval(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: cx + r * x0, y: cy + r * y0,
                                       width: r * (x1 - x0), height: r * (y1 - y0)))
            }
            let fur = Color(red: 0.36, green: 0.25, blue: 0.17)
            ctx.fill(oval(-3.2, -0.15, -0.8, 0.55), with: .color(fur))   // Rücken
            ctx.fill(oval(-1.5, -0.75, 1.1, 0.6), with: .color(fur))     // Kopf
            ctx.fill(oval(-0.95, -0.85, -0.6, -0.5), with: .color(fur))  // Ohr
            ctx.fill(oval(0.2, -0.3, 1.6, 0.5),
                     with: .color(Color(red: 0.62, green: 0.49, blue: 0.38)))  // Schnauze
            ctx.fill(oval(1.3, -0.25, 1.65, 0.02), with: .color(.black))  // Nase
            ctx.fill(oval(0.05, -0.45, 0.3, -0.2), with: .color(.black))  // Auge
            var waterline = Path()
            waterline.move(to: CGPoint(x: cx - r * 3.4, y: cy + r * 0.5))
            waterline.addLine(to: CGPoint(x: cx + r * 1.7, y: cy + r * 0.5))
            ctx.stroke(waterline, with: .color(.white.opacity(0.35)),
                       style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))

            // Schilf im Vordergrund links
            for i in 0..<7 {
                let x = w * (0.02 + Double(i) * 0.022)
                let top = h * (0.50 + Double(i % 3) * 0.06)
                var reed = Path()
                reed.move(to: CGPoint(x: x, y: h))
                reed.addQuadCurve(to: CGPoint(x: x + w * 0.02, y: top),
                                  control: CGPoint(x: x - w * 0.01, y: (h + top) / 2))
                ctx.stroke(reed, with: .color(Color(red: 0.30, green: 0.40, blue: 0.20)),
                           style: StrokeStyle(lineWidth: max(1, h * 0.014), lineCap: .round))
            }
        }
    }

    /// Fläche unter einer Sinuslinie (Anteile von Breite/Höhe) bis zum unteren Rand.
    private func wave(w: CGFloat, h: CGFloat, baseY: Double, amp: Double,
                      freq: Double, phase: Double) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: h))
        let steps = 40
        for i in 0...steps {
            let t = Double(i) / Double(steps)
            p.addLine(to: CGPoint(x: w * t, y: h * (baseY + amp * sin(t * freq * 2 * .pi + phase))))
        }
        p.addLine(to: CGPoint(x: w, y: h))
        p.closeSubpath()
        return p
    }
}

// MARK: - Demo: List Row with Share Swipe

private struct DemoRowSwipe: View {
    private let shareWidth: CGFloat = 72
    private let rowHeight:  CGFloat = 74   // matches actual ArticleRowView height

    @State private var animOffset: CGFloat = 0

    private var safeTop: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.windows.first(where: { $0.isKeyWindow })?.safeAreaInsets.top ?? 44
    }

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: safeTop + 62)

            // Leading: blue circle-pill share button (matches ArticleRowView leading swipe)
            ZStack(alignment: .leading) {
                VStack(spacing: 3) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(Color.blue)
                        .clipShape(Circle())
                        .shadow(color: .black.opacity(0.18), radius: 4, x: 0, y: 2)
                        .shadow(color: .black.opacity(0.10), radius: 1, x: 0, y: 1)
                    Text(L("articleActions.share"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .frame(width: shareWidth, height: rowHeight)
                .tourAnchor("cardShareArea")

                rowBody.offset(x: animOffset)
            }
            .frame(height: rowHeight)
            .clipped()

            Divider()
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground).ignoresSafeArea())
        // Swipe demo animation — loops: slide in → pause → slide back → pause
        .task {
            animOffset = 0
            try? await Task.sleep(for: .seconds(0.5))
            while !Task.isCancelled {
                withAnimation(.spring(response: 0.55, dampingFraction: 0.82)) {
                    animOffset = shareWidth
                }
                try? await Task.sleep(for: .seconds(1.4))
                withAnimation(.spring(response: 0.42, dampingFraction: 0.9)) {
                    animOffset = 0
                }
                try? await Task.sleep(for: .seconds(1.0))
            }
        }
    }

    private var rowBody: some View {
        HStack(spacing: 12) {
            // Thumbnail — 72×54 matching ArticleRowView
            DemoHeroImage()
                .frame(width: 72, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 3) {
                Text(L("onboarding.demo.sampleArticle.title"))
                    .font(.body.weight(.semibold))
                    .lineLimit(2)
                Text(L("onboarding.demo.sampleArticle.meta"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.leading, 16)
        .padding(.vertical, 10)
        .background(Color(.systemBackground))
    }
}

// MARK: - Demo: Reader menu (used inside DemoReaderView)

/// Das aufgeklappte „…“-Menü über dem Dock, wie im Reader.
private struct DemoReaderMenu: View {
    private var safeBottom: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.windows.first(where: { $0.isKeyWindow })?.safeAreaInsets.bottom ?? 0
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            VStack(spacing: 0) {
                row(icon: "star",           label: L("articleReader.topMenu.favorite"))
                row(icon: "magnifyingglass", label: L("articleReader.sideMenu.find"))
                row(icon: "speaker.wave.2", label: L("articleReader.sideMenu.startReadAloud"))
                row(icon: "scroll",         label: L("articleReader.handsFree.start"))
                row(icon: "tag",            label: L("articleReader.sideMenu.editTags"))
                    .tourAnchor("menuTags")
                row(icon: "bell",           label: L("articleReader.sideMenu.setReminder"))
                    .tourAnchor("menuReminders")
                row(icon: "textformat.size", label: L("articleReader.topMenu.appearance"))
                    .tourAnchor("menuAppearance")
                Divider().padding(.horizontal, 18).padding(.vertical, 2)
                row(icon: "trash",          label: L("common.delete"), tint: .red)
            }
            .padding(.vertical, 8)
            .frame(width: 280)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 26))
            .shadow(color: .black.opacity(0.3), radius: 20, y: 8)
            .tourAnchor("readerMenu")
        }
        // Über dem Dock: dessen Höhe (58) plus Abstand.
        .padding(.bottom, max(safeBottom - 10, 12) + 66)
        .padding(.trailing, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .ignoresSafeArea()
    }

    private func row(icon: String, label: String, tint: Color? = nil) -> some View {
        HStack {
            Text(label).font(.subheadline)
            Spacer()
            Image(systemName: icon).font(.system(size: 16))
        }
        .foregroundStyle(tint ?? .primary)
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
    }
}

// MARK: - Demo: Reader (phases .reader and .highlights)

private struct DemoReaderView: View {
    let showHighlights: Bool
    var showMenu: Bool = true

    /// Dieselbe Akzentfarbe wie im Reader: Kopffläche und Tonstufen.
    @AppStorage("merlin_accent_progress_color") private var accentColorHex: String = "#FF3B30"

    /// Spiegelt `HighlightToolbarView.colors` im Reader.
    private let highlightColors = ["#fde68a", "#bbf7d0", "#bfdbfe", "#fbcfe8", "#fed7aa"]

    /// Tonstufen Akzent → Hintergrund wie `ArticleReaderView.accentSteps`.
    private let accentSteps: [(height: CGFloat, amount: Double)] =
        [(14, 0.75), (12, 0.55), (10, 0.35), (8, 0.15)]

    private var safeTop: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.windows.first(where: { $0.isKeyWindow })?.safeAreaInsets.top ?? 44
    }

    private var safeBottom: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.windows.first(where: { $0.isKeyWindow })?.safeAreaInsets.bottom ?? 0
    }

    private var screenWidth: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.windows.first(where: { $0.isKeyWindow })?.bounds.width ?? 390
    }

    private var accent: Color { Color(hexString: accentColorHex) ?? .red }

    /// Lesbare Vordergrundfarbe auf der Akzentfläche (wie `onAccentHex` im Reader).
    private var onAccent: Color {
        let s = accentColorHex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard s.count >= 6, let v = UInt32(s.prefix(6), radix: 16) else { return .white }
        func lin(_ c: UInt32) -> Double {
            let x = Double(c) / 255
            return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
        }
        let l = 0.2126 * lin(v >> 16 & 0xff) + 0.7152 * lin(v >> 8 & 0xff) + 0.0722 * lin(v & 0xff)
        return l > 0.35 ? Color(red: 0.11, green: 0.11, blue: 0.12) : .white
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            // Article content (non-scrollable for predictable spotlight positions)
            Group {
                if showHighlights {
                    highlightScene
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        articleHeader
                        Text(L("onboarding.demo.sampleArticle.body"))
                            .font(.body).lineSpacing(4)
                            .padding(.horizontal, 20)
                            // Der Text weicht, nicht der Kopf: er wird unten abgeschnitten.
                            .layoutPriority(-1)
                        Spacer(minLength: 0)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Color(.systemBackground))

            // Untere Leiste wie `ArticleReaderView.bottomBar`.
            if !showHighlights {
                demoBottomBar
            }

            // Lesemenü in der Reader-Phase; fehlt, wenn showMenu false ist
            // (es liegt dann über dem Dimmer oder die untere Leiste ist dran).
            if showMenu && !showHighlights {
                DemoReaderMenu()
            }
        }
        .ignoresSafeArea()
    }

    // Plakat-Header wie `ArticleReaderView.articleHeader`: Akzentfläche mit
    // Topline, Titel, Teaser und Metazeile, darunter das Titelbild randlos auf
    // der Fläche und die Tonstufen zum Text.
    private var articleHeader: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("rbb|24")
                    Spacer(minLength: 0)
                    Text(L("onboarding.demo.sampleArticle.tag")).lineLimit(1)
                }
                .font(.system(size: 11, weight: .bold))
                .tracking(2.0)
                .padding(.bottom, 8)
                .overlay(alignment: .bottom) { onAccent.frame(height: 2) }

                Text(L("onboarding.demo.sampleArticle.title"))
                    .font(.system(size: 32, weight: .heavy))
                    .tracking(-1)
                    .fixedSize(horizontal: false, vertical: true)

                Text(L("onboarding.demo.sampleArticle.teaser"))
                    .font(.system(size: 16, weight: .medium))
                    .fixedSize(horizontal: false, vertical: true)

                Text(L("onboarding.demo.sampleArticle.byline"))
                    .font(.system(size: 11, weight: .bold))
                    .tracking(1.0)
                    .lineLimit(1)
                    .padding(.top, 8)
                    .overlay(alignment: .top) { onAccent.frame(height: 2) }
            }
            .foregroundStyle(onAccent)
            .padding(.horizontal, 20)
            .padding(.top, safeTop + 28)
            .padding(.bottom, 22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(accent)

            // Feste Höhe statt aspectRatio: der Canvas ist sonst beliebig
            // stauchbar und wurde vom überlangen Text darunter auf 0 gedrückt.
            DemoHeroImage()
                .frame(maxWidth: .infinity)
                .frame(height: screenWidth * 9 / 16)
                .clipped()
            .padding(.bottom, 14)
            .background(accent)

            ForEach(accentSteps.indices, id: \.self) { i in
                Rectangle()
                    .fill(accent.mix(with: Color(.systemBackground),
                                     by: 1 - accentSteps[i].amount, in: .perceptual))
                    .frame(height: accentSteps[i].height)
            }
            Color.clear.frame(height: 16)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Zurück, Archivieren, Teilen, Aktionen – in der Akzentfarbe getönt.
    private var demoBottomBar: some View {
        let icons = ["chevron.left", "archivebox.fill", "square.and.arrow.up", "ellipsis"]
        return HStack(spacing: 0) {
            ForEach(icons.indices, id: \.self) { i in
                let icon = Image(systemName: icons[i])
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(onAccent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if icons[i] == "square.and.arrow.up" {
                    icon.tourAnchor("dockShare")
                } else {
                    icon
                }
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 58)
        .background(accent.opacity(0.97), in: Capsule())
        .tourAnchor("readerBottomBar")
        .padding(.horizontal, 20)
        .padding(.bottom, max(safeBottom - 10, 12))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }

    private var highlightedSampleText: AttributedString {
        var str = AttributedString(L("onboarding.demo.sampleHighlight"))
        if let range = str.range(of: L("onboarding.demo.sampleHighlightPhrase")) {
            str[range].backgroundColor = UIColor(Color(hexString: highlightColors[0]) ?? .yellow)
        }
        return str
    }

    // Mitten im Artikel gescrollt: Text mit gelber Markierung, darüber die
    // Leiste am oberen Bildschirmrand wie `HighlightToolbarView` (die Auswahl
    // liegt in der unteren Hälfte, deshalb dockt sie oben an).
    private var highlightScene: some View {
        VStack(alignment: .leading, spacing: 0) {
            highlightToolbar
                .tourAnchor("highlightToolbar")

            VStack(alignment: .leading, spacing: 16) {
                Text(L("onboarding.demo.sampleArticle.body"))
                    .lineLimit(4)
                    .foregroundStyle(.secondary)
                Text(highlightedSampleText)
            }
            .font(.body)
            .lineSpacing(4)
            .padding(.horizontal, 20)
            .padding(.top, 28)

            Spacer(minLength: 0)
        }
    }

    private var highlightToolbar: some View {
        let diameter: CGFloat = 40
        return VStack(spacing: 10) {
            Text(L("articleReader.highlightToolbar.title"))
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 14) {
                ForEach(highlightColors, id: \.self) { hex in
                    Circle()
                        .fill(Color(hexString: hex) ?? .yellow)
                        .frame(width: diameter, height: diameter)
                        .overlay(Circle().stroke(.white.opacity(0.35), lineWidth: 2.5))
                }
                Rectangle()
                    .fill(Color(.separator))
                    .frame(width: 1, height: diameter * 0.625)
                toolbarButton(icon: "text.bubble", tint: .primary, diameter: diameter)
                toolbarButton(icon: "xmark", tint: .red, diameter: diameter)
            }
            .padding(.horizontal, 16)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, safeTop + 14)
        .padding(.bottom, 18)
        .background(
            Color(.systemBackground)
                .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
        )
    }

    private func toolbarButton(icon: String, tint: Color, diameter: CGFloat) -> some View {
        Circle()
            .fill(Color(.systemGray5))
            .frame(width: diameter, height: diameter)
            .overlay(
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(tint)
            )
    }
}

// MARK: - Glass card

/// Hintergrund der Schrittkarte: ab iOS 26 Liquid Glass, darunter die
/// bisherige dunkle Fläche.
private struct TourGlassCard: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 26)
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content.background(
                shape.fill(Color(white: 0.11))
                    .overlay(shape.strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5))
            )
        }
    }
}

/// Weiße Buttons der Tour vor iOS 26.
private struct FallbackTourButton: View {
    let title: String
    let prominent: Bool
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isEnabled ? Color.black : Color.black.opacity(0.3))
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(isEnabled ? Color.white : Color.white.opacity(0.4),
                            in: RoundedRectangle(cornerRadius: 14))
                .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Accent color picker

/// `UIColorPickerViewController` als Popover-Inhalt: Titel frei wählbar,
/// ohne Deckkraft, meldet jede Änderung sofort.
private struct AccentColorPickerSheet: UIViewControllerRepresentable {
    let title: String
    let color: UIColor
    let onChange: (UIColor) -> Void
    let onDone: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIColorPickerViewController {
        let picker = UIColorPickerViewController()
        picker.title = title
        picker.supportsAlpha = false
        picker.selectedColor = color
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIColorPickerViewController, context: Context) {
        context.coordinator.parent = self
    }

    @MainActor
    final class Coordinator: NSObject, UIColorPickerViewControllerDelegate {
        var parent: AccentColorPickerSheet
        init(_ parent: AccentColorPickerSheet) { self.parent = parent }

        func colorPickerViewController(_ viewController: UIColorPickerViewController,
                                       didSelect color: UIColor, continuously: Bool) {
            parent.onChange(color)
        }

        func colorPickerViewControllerDidFinish(_ viewController: UIColorPickerViewController) {
            parent.onDone()
        }
    }
}

// MARK: - Main Tour View

struct OnboardingTourView: View {
    @Binding var isPresented: Bool

    @State private var stepIndex = 0
    @State private var anchors: [String: CGRect] = [:]
    @State private var plusButtonFrame: CGRect? = nil
    @State private var shakeAngle: Double = 0
    @AppStorage("merlinIsCardView") private var isCardView: Bool = true
    @AppStorage("merlin_developer_mode") private var developerMode: Bool = false
    /// Dieselbe Einstellung wie „Akzentfarbe“ im Erscheinungsbild des Lesemenüs.
    @AppStorage("merlin_accent_progress_color") private var accentColorHex: String = "#FF3B30"
    @State private var initialAccentColorHex: String? = nil
    /// Beim Öffnen festgehalten, damit sich die Schrittzahl während der Tour
    /// nicht verschiebt, wenn die Server-Einstellungen später eintreffen.
    @State private var showRetentionStep: Bool? = nil
    /// Farbwähler für eine eigene Akzentfarbe (Popover über der Karte).
    @State private var showAccentColorPicker = false
    private let genios = GeniosLibraryStore.shared
    @State private var showGeniosPicker = false
    @Environment(\.colorScheme) private var colorScheme

    /// Dim opacity: lighter in dark mode so the spotlight cutout stays visible
    /// against an already-dark background.
    private var dimOpacity: Double { colorScheme == .dark ? 0.55 : 0.72 }

    private var tourSteps: [TourStep] {
        makeTourSteps(retentionBody: RetentionStore.shared.summaryText,
                      isCardView: isCardView,
                      showRetention: showRetentionStep ?? retentionStepAvailable,
                      showGenios: !genios.libraries.isEmpty)
    }

    /// Löschfrist-Schritt nur, wenn der Server eine Frist kennt oder es Nextcloud
    /// ist (deren Einstellungen kommen evtl. erst nach dem Start der Tour);
    /// der merlin-standalone-server hat keine Löschfrist.
    private var retentionStepAvailable: Bool {
        RetentionStore.shared.isSupported || CredentialsStore.shared.supportsNextcloudOnlyFeatures
    }
    /// Index auf die vorhandenen Schritte begrenzt (Absturzschutz, falls sich
    /// die Schrittliste während der Tour ändert).
    private var currentIndex: Int { min(stepIndex, tourSteps.count - 1) }
    private var step: TourStep { tourSteps[currentIndex] }
    private var isLast: Bool   { currentIndex == tourSteps.count - 1 }

    private var windowSafeTop: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.windows.first(where: { $0.isKeyWindow })?.safeAreaInsets.top ?? 44
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                // Layer 1 – demo content (behind dim)
                phaseBackground(geo: geo)
                    .id(stepIndex)

                // Layer 2 – dim with optional spotlight cutout
                dimLayer(geo: geo)

                // Layer 2c – flyout panel above dim (Navigation Menu step only).
                // Keeps the flyout unaffected by the dim while the background behind it is dimmed.
                if step.phase == .leftFlyout, step.anchorKey == "leftFlyout" {
                    DemoLeftFlyout(animated: true)
                        .allowsHitTesting(false)
                }

                // Layer 2d – reader menu above dim (Reader Menu step only).
                if step.phase == .reader, step.anchorKey == "readerMenu" {
                    DemoReaderMenu()
                        .allowsHitTesting(false)
                }

                // Layer 2b – debug: show scanned plusButton frame (developer mode only)
                if developerMode, step.anchorKey == "plusButton" {
                    // Red border on the chosen frame
                    if let f = plusButtonFrame {
                        Rectangle()
                            .strokeBorder(Color.red, lineWidth: 2)
                            .frame(width: f.width, height: f.height)
                            .position(x: f.midX, y: f.midY)
                        Text("BEST x:\(Int(f.midX)) y:\(Int(f.midY)) \(Int(f.width))×\(Int(f.height))")
                            .font(.system(size: 10, weight: .bold).monospacedDigit())
                            .foregroundStyle(.red)
                            .padding(4)
                            .background(Color.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 4))
                            .position(x: f.midX, y: f.maxY + 14)
                    }
                    // List all views found in the nav bar strip
                    VStack(alignment: .leading, spacing: 3) {
                        if plusButtonFrame == nil {
                            Text("plusButtonFrame: nil").foregroundStyle(.red)
                        }
                        Text("Nav-bar views (\(debugNavViews.count)):").foregroundStyle(.yellow)
                        ForEach(Array(debugNavViews.enumerated()), id: \.offset) { _, v in
                            Text("\(v.type)  x:\(Int(v.frame.midX)) y:\(Int(v.frame.midY)) \(Int(v.frame.width))×\(Int(v.frame.height))")
                        }
                    }
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(8)
                    .background(Color.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 8))
                    .frame(maxWidth: geo.size.width - 40, alignment: .leading)
                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
                }

                // Layer 3a – shake icon, centered on screen (Shake to Undo step only)
                if step.systemImage == "arrow.uturn.backward" {
                    ZStack {
                        if developerMode {
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(Color.red, lineWidth: 2)
                                .background(Color.red.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
                                .frame(width: 160, height: 160)
                        }
                        Image(systemName: "iphone.gen2.motion")
                            .font(.system(size: 144, weight: .thin))
                            .foregroundStyle(.white.opacity(0.92))
                            .shadow(color: .black.opacity(0.35), radius: 20, y: 6)
                            .rotationEffect(.degrees(shakeAngle))
                            .animation(
                                .easeInOut(duration: 0.1)
                                .repeatForever(autoreverses: true),
                                value: shakeAngle
                            )
                    }
                    .overlay(alignment: .bottom) {
                        if developerMode {
                            Text("SF: iphone.gen2.motion")
                                .font(.system(size: 9, weight: .semibold).monospacedDigit())
                                .foregroundStyle(.red)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Color.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 4))
                                .offset(y: 22)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    .ignoresSafeArea()
                    .zIndex(99)
                    .onAppear { shakeAngle = 14 }
                    .onDisappear { shakeAngle = 0 }
                }

                // Layer 3b – step card (always on top). Unten, außer wenn das
                // Hervorgehobene unten liegt. Die Karte ist so hoch wie ihr
                // Inhalt; reicht der Platz nicht (Querformat, große Schrift),
                // scrollt der Text (siehe `stepCard`).
                let bottomInset = geo.safeAreaInsets.bottom + 28
                let topInset = windowSafeTop + 12
                VStack(spacing: 0) {
                    stepCard
                }
                .padding(.horizontal, 20)
                .padding(.top, topInset)
                .padding(.bottom, bottomInset)
                .frame(maxWidth: .infinity, maxHeight: .infinity,
                       alignment: cardOnTop(geo: geo) ? .top : .bottom)
                .zIndex(100)
            }
            .ignoresSafeArea()
        }
        .ignoresSafeArea()
        .accessibilityAddTraits(.isModal)
        .onPreferenceChange(TourAnchorKey.self) { anchors = $0 }
        .onAppear {
            if showRetentionStep == nil { showRetentionStep = retentionStepAvailable }
            refreshPlusButton()
        }
        .onChange(of: stepIndex) { _, _ in
            if step.anchorKey == "plusButton" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { refreshPlusButton() }
            }
        }
        .task { await genios.refresh() }
        .sheet(isPresented: $showGeniosPicker) {
            NavigationStack {
                GeniosLibraryPickerView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(L("common.done")) { showGeniosPicker = false }
                        }
                    }
            }
        }
    }

    /// Walks the UIKit view tree to find the nav bar's trailing button frame.
    /// Toolbar items bypass SwiftUI preferences, so this is the only reliable method.
    @State private var debugNavViews: [(type: String, frame: CGRect)] = []

    private func refreshPlusButton() {
        // Kartenansicht: „+“ schwebt als Glas-Knopf und meldet seinen Rahmen selbst.
        if let frame = LiveTourAnchors.plusButton {
            plusButtonFrame = frame
            return
        }
        guard let window = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first?.windows.first(where: { $0.isKeyWindow })
        else { return }

        let safeTop = window.safeAreaInsets.top
        var best: CGRect? = nil
        var found: [(String, CGRect)] = []

        func scan(_ view: UIView) {
            if !view.isHidden, view.alpha > 0 {
                let f = view.convert(view.bounds, to: window)
                // Collect every non-trivial leaf view in the nav bar strip
                if f.width > 5, f.height > 5,
                   f.midY > safeTop, f.midY < safeTop + 54,
                   f.midX > window.bounds.width * 0.5 {
                    found.append((String(describing: type(of: view)), f))
                    // Pick the rightmost interactive view as the button
                    if view.isUserInteractionEnabled, f.width < 100 {
                        if best == nil || f.midX > best!.midX { best = f }
                    }
                }
            }
            view.subviews.forEach { scan($0) }
        }
        scan(window)

        debugNavViews = found.map { (type: $0.0, frame: $0.1) }
        plusButtonFrame = best
    }

    // MARK: Phase background

    @ViewBuilder
    private func phaseBackground(geo: GeometryProxy) -> some View {
        switch step.phase {
        case .list:
            Color.clear  // actual app shows through

        case .leftFlyout:
            if step.anchorKey == "leftFlyout" {
                // Flyout is rendered above the dim in a separate layer; show only background here.
                Color(.systemGroupedBackground).ignoresSafeArea()
            } else {
                DemoLeftFlyout(animated: false)
            }

        case .cardSwipe:
            DemoRowSwipe()

        case .reader:
            // Lesemenü im Hintergrund, außer es liegt über dem Dimmer
            // (Schritt Lesemenü) oder die untere Leiste ist dran.
            DemoReaderView(showHighlights: false,
                           showMenu: step.anchorKey != "readerMenu"
                               && step.anchorKey != "readerBottomBar"
                               && step.anchorKey != "dockShare")

        case .highlights:
            DemoReaderView(showHighlights: true)
        }
    }

    // MARK: Dim layer

    @ViewBuilder
    private func dimLayer(geo: GeometryProxy) -> some View {
        let rect   = spotlightRect(geo: geo)
        let radius = spotlightRadius

        switch step.phase {
        case .reader, .highlights:
            if step.anchorKey == "readerMenu" {
                // Full-screen dim — menu is rendered above this in the ZStack.
                Color.black.opacity(dimOpacity).ignoresSafeArea()
            } else if let r = rect {
                ZStack {
                    SpotlightMask(rect: r, radius: radius)
                        .fill(Color.black.opacity(dimOpacity), style: FillStyle(eoFill: true))
                        .ignoresSafeArea()
                    spotlightRing(rect: r, radius: radius)
                }
            }

        default:
            if step.anchorKey == "leftFlyout" {
                // Full-screen dim — flyout panel is rendered above this in the ZStack.
                Color.black.opacity(dimOpacity).ignoresSafeArea()
            } else if let r = rect {
                ZStack {
                    SpotlightMask(rect: r, radius: radius)
                        .fill(Color.black.opacity(dimOpacity), style: FillStyle(eoFill: true))
                        .ignoresSafeArea()
                    spotlightRing(rect: r, radius: radius)
                }
            } else {
                Color.black.opacity(dimOpacity).ignoresSafeArea()
            }
        }
    }

    /// A luminous stroke ring drawn around the spotlight cutout.
    /// In dark mode this outlines the highlighted area that would otherwise
    /// blend into the dark dim; in light mode it provides a subtle polish.
    @ViewBuilder
    private func spotlightRing(rect: CGRect, radius: CGFloat) -> some View {
        let inset = rect.insetBy(dx: -10, dy: -10)
        let r     = min(radius, min(inset.width, inset.height) / 2)
        RoundedRectangle(cornerRadius: r)
            .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.45 : 0.25), lineWidth: 1.5)
            .frame(width: inset.width, height: inset.height)
            .position(x: inset.midX, y: inset.midY)
            .ignoresSafeArea()
    }

    // MARK: Spotlight rect

    private func spotlightRect(geo: GeometryProxy) -> CGRect? {
        guard let key = step.anchorKey else { return nil }
        if key == "plusButton" { return plusButtonFrame }
        return anchors[key]
    }

    /// Karte oben, wenn der Schritt es verlangt oder das Hervorgehobene in der
    /// unteren Bildschirmhälfte liegt (z. B. Erinnern/Melden im Lesemenü) –
    /// sonst läge die Karte darüber.
    private func cardOnTop(geo: GeometryProxy) -> Bool {
        if step.cardOnTop { return true }
        // Ganze Menüs (Schritte Navigations-/Lesemenü) sind bildschirmhoch.
        guard let rect = spotlightRect(geo: geo),
              rect.height < geo.size.height * 0.6 else { return false }
        return rect.midY > geo.size.height / 2
    }

    /// Spotlight corner radius for the current step.
    /// 999 → clamped to a perfect circle by SpotlightMask.
    private var spotlightRadius: CGFloat {
        step.anchorKey == "plusButton" ? 999 : 16
    }

    // MARK: Step card

    private var stepCard: some View {
        VStack(spacing: 0) {
            // Progress dots
            HStack(spacing: 6) {
                ForEach(0 ..< tourSteps.count, id: \.self) { i in
                    Capsule()
                        .fill(i == currentIndex ? Color.white : Color.white.opacity(0.28))
                        .frame(width: i == currentIndex ? 22 : 6, height: 6)
                }
            }
            .padding(.top, 20)
            .padding(.bottom, 16)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(String(format: L("onboarding.progress"),
                                       currentIndex + 1, tourSteps.count))

            // Passt der Inhalt nicht (Querformat, große Schrift), scrollt er;
            // Fortschritt und Buttons bleiben sichtbar.
            ViewThatFits(in: .vertical) {
                stepContent
                ScrollView(showsIndicators: true) { stepContent }
                    .scrollBounceBehavior(.basedOnSize)
            }

            HStack(spacing: 10) {
                tourButton(L("common.back"), prominent: false) {
                    withAnimation { stepIndex = currentIndex - 1 }
                }
                .disabled(currentIndex == 0)

                tourButton(isLast ? L("onboarding.buttons.getStarted") : L("common.next"),
                           prominent: true) {
                    if isLast { finish() }
                    else { withAnimation { stepIndex = currentIndex + 1 } }
                }
            }
            .padding(.bottom, isLast ? 20 : 4)

            // Jederzeit beenden, ohne alle Schritte durchzutippen.
            if !isLast {
                Button {
                    finish(skipped: true)
                } label: {
                    Text(L("onboarding.buttons.skip"))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.bottom, 6)
            }
        }
        .padding(.horizontal, 18)
        // Nur die Breite begrenzen: ein `maxHeight` würde die Karte auf die
        // ganze verfügbare Höhe aufziehen.
        .frame(maxWidth: 520)
        .modifier(TourGlassCard())
        // Glas und Buttons immer dunkel, damit der weiße Text lesbar bleibt.
        .environment(\.colorScheme, .dark)
    }

    /// Zurück/Weiter: ab iOS 26 Liquid-Glass-Buttons (Weiter in der Akzentfarbe),
    /// darunter die bisherigen weißen Flächen.
    @ViewBuilder
    private func tourButton(_ title: String, prominent: Bool,
                            action: @escaping () -> Void) -> some View {
        if #available(iOS 26.0, *) {
            let label = Text(title)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 34)
            if prominent {
                Button(action: action) { label }
                    .buttonStyle(.glassProminent)
                    .tint(Color(hexString: accentColorHex) ?? .red)
                    .controlSize(.large)
            } else {
                Button(action: action) { label }
                    .buttonStyle(.glass)
                    .controlSize(.large)
            }
        } else {
            FallbackTourButton(title: title, prominent: prominent, action: action)
        }
    }

    /// Symbol, Titel, Text und ggf. Farbwahl des aktuellen Schritts.
    private var stepContent: some View {
        VStack(spacing: 0) {
            Image(systemName: step.systemImage)
                .font(.system(size: 36, weight: .medium))
                .foregroundStyle(step.showsAccentPicker ? (Color(hexString: accentColorHex) ?? .white) : .white)
                .frame(height: 46)
                .padding(.bottom, 12)
                .accessibilityHidden(true)

            Text(step.title)
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 8)
                .accessibilityAddTraits(.isHeader)

            Text(step.body)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.82))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
                .padding(.bottom, 24)

            if step.showsAccentPicker {
                accentColorChooser
                    .padding(.bottom, 24)
            }

            if step.showsGeniosChooser {
                geniosChooser
                    .padding(.bottom, 24)
            }

            if step.showsCrossPromo {
                crossPromoList
                    .padding(.bottom, 24)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Other Merlin apps

    /// Die anderen Merlin-Apps, je Zeile Nutzen und Aktion. Die Web-Oberfläche
    /// öffnet sich direkt; Erweiterungen installiert man am Rechner, deshalb
    /// wird ihr Store-Link geteilt (Mail, Nachrichten, AirDrop) statt geöffnet.
    private var crossPromoList: some View {
        VStack(spacing: 10) {
            if let web = MerlinPlatformLinks.web {
                crossPromoRow(icon: "globe", text: L("onboarding.crossPromo.web")) {
                    Link(destination: web) { crossPromoActionLabel(L("onboarding.crossPromo.webAction")) }
                }
            }
            crossPromoRow(icon: "puzzlepiece.extension", text: L("onboarding.crossPromo.firefox")) {
                ShareLink(item: MerlinPlatformLinks.firefox) {
                    crossPromoActionLabel(L("onboarding.crossPromo.shareLink"))
                }
            }
            crossPromoRow(icon: "envelope", text: L("onboarding.crossPromo.thunderbird")) {
                ShareLink(item: MerlinPlatformLinks.thunderbird) {
                    crossPromoActionLabel(L("onboarding.crossPromo.shareLink"))
                }
            }
        }
    }

    private func crossPromoRow<Action: View>(icon: String, text: String,
                                             @ViewBuilder action: () -> Action) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 28)
                .accessibilityHidden(true)
            Text(text)
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.9))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            action()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }

    private func crossPromoActionLabel(_ title: String) -> some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color(hexString: accentColorHex) ?? .red, in: Capsule())
            .fixedSize()
    }

    // MARK: Library card

    /// Angehakte Bibliotheken und der Weg zur Liste; die passt nicht in die Karte.
    private var geniosChooser: some View {
        VStack(spacing: 10) {
            ForEach(genios.selected) { library in
                Label(library.name, systemImage: "checkmark")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.9))
            }
            Button {
                showGeniosPicker = true
            } label: {
                crossPromoActionLabel(L("onboarding.genios.choose"))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Accent color

    private var accentColorChooser: some View {
        HStack(spacing: 10) {
            ForEach(accentColorPresets, id: \.self) { hex in
                let selected = accentColorHex.uppercased() == hex
                Button {
                    setAccentColor(hex)
                } label: {
                    Circle()
                        .fill(Color(hexString: hex) ?? .red)
                        .frame(width: 32, height: 32)
                        .overlay(Circle().strokeBorder(Color.white, lineWidth: selected ? 3 : 0))
                        .overlay(Circle().strokeBorder(Color(white: 0.11), lineWidth: selected ? 1.5 : 0)
                            .padding(3))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }

            // Eigener Farbwähler als Popover über der Karte; der SwiftUI-
            // ColorPicker öffnet ein Sheet von unten, das die Karte verdeckt
            // und dessen Farbfeld am unteren Rand abgeschnitten war.
            let isCustom = !accentColorPresets.contains(accentColorHex.uppercased())
            Button {
                showAccentColorPicker = true
            } label: {
                Circle()
                    .fill(AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red],
                                          center: .center))
                    .frame(width: 32, height: 32)
                    .overlay(Circle().strokeBorder(Color.white, lineWidth: isCustom ? 3 : 0))
                    .overlay(Circle().fill(Color(hexString: accentColorHex) ?? .red)
                        .padding(8)
                        .opacity(isCustom ? 1 : 0))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("onboarding.accentColor.custom"))
            .accessibilityAddTraits(isCustom ? .isSelected : [])
            .popover(isPresented: $showAccentColorPicker, arrowEdge: .bottom) {
                AccentColorPickerSheet(
                    title: L("onboarding.accentColor.custom"),
                    color: UIColor(Color(hexString: accentColorHex) ?? .red),
                    onChange: { setAccentColor(Color(uiColor: $0).hexString) },
                    onDone: { showAccentColorPicker = false })
                .frame(minWidth: 320, idealWidth: 360, minHeight: 400, idealHeight: 460)
                .presentationCompactAdaptation(.popover)
            }
        }
    }

    private func setAccentColor(_ hex: String) {
        if initialAccentColorHex == nil { initialAccentColorHex = accentColorHex }
        accentColorHex = hex
        PreferencesStore.shared.accentProgressColorHex = hex
    }

    /// Schickt eine in der Tour geänderte Akzentfarbe einmalig an den Server
    /// (wie das Erscheinungsbild im Lesemenü), statt bei jeder Bewegung im ColorPicker.
    private func pushAccentColorIfChanged() {
        guard let initial = initialAccentColorHex, initial != accentColorHex else { return }
        Task {
            do {
                try await MerlinAPI.shared.updateSettings(PreferencesStore.shared.toServerDict())
            } catch {
                if case MerlinAPIError.networkError = error {
                    SettingsSyncQueue.shared.markDirty()
                }
            }
        }
    }

    // MARK: Finish

    /// Beendet die Tour. Übersprungen ist der Löschfrist-Schritt ungesehen:
    /// dann bleibt ein offener Hinweis bestehen und erscheint als Meldung.
    private func finish(skipped: Bool = false) {
        pushAccentColorIfChanged()
        // Nur, wenn die Frage zu sehen war: sonst fragt die Web-Oberfläche noch.
        if step.showsGeniosChooser {
            Task { await genios.markAsked() }
        }
        UserDefaults.standard.set(true, forKey: "merlin_tour_done")
        // Die Tour enthält den Löschfrist-Schritt: ein offener Hinweis ist damit erledigt.
        if !skipped, showRetentionStep ?? retentionStepAvailable {
            Task { await RetentionStore.shared.acknowledgeNotice() }
        }
        withAnimation(.easeInOut(duration: 0.25)) { isPresented = false }
    }
}
