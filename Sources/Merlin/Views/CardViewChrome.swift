import SwiftUI
import UIKit

// MARK: – Schwebende Bedienelemente der Artikelliste
//
// In Karten- und Listenansicht gibt es keine Navigationsleiste und kein
// Seitenmenü mehr. Stattdessen
// schweben oben links der Tag-Filter, oben rechts Suche und „+“ und unten
// mittig eine Leiste aus Medienart-Picker (Text/Video/Audio/Dateien) und
// Kategorie-Menü (Weiterlesen/Ungelesen/Favoriten/Archiv) und Tags; oben
// links neben dem Filter Erinnerungen und Einstellungen. Alles blendet beim
// Runterscrollen aus und beim Hochscrollen wieder ein (ArticleListView).

/// Bildschirmrahmen des schwebenden „+“-Knopfs für den Tour-Schritt
/// „plusButton“: Der Knopf liegt nicht mehr in der Navigationsleiste, die
/// UIKit-Suche der Tour findet ihn dort also nicht.
@MainActor
enum LiveTourAnchors {
    static var plusButton: CGRect?
}

// MARK: – Zugriff auf die UIScrollView der Liste

/// SwiftUI bietet keinen Weg, das Ausrollen einer `List` anzuhalten; dafür
/// braucht es die UIScrollView darunter.
@MainActor
final class ScrollViewHolder {
    weak var scrollView: UIScrollView?
}

/// Unsichtbarer Zeilenhintergrund, der die umgebende UIScrollView meldet.
struct ScrollViewGrabber: UIViewRepresentable {
    let holder: ScrollViewHolder

    func makeUIView(context: Context) -> Probe {
        let view = Probe()
        view.holder = holder
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: Probe, context: Context) {}

    final class Probe: UIView {
        var holder: ScrollViewHolder?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            var parent = superview
            while let view = parent, !(view is UIScrollView) { parent = view.superview }
            if let scrollView = parent as? UIScrollView { holder?.scrollView = scrollView }
        }
    }
}

// MARK: – Glas-Hintergründe

/// Liquid Glass ab iOS 26, darunter Material mit Schatten und Haarlinie.
struct FloatingGlass<S: Shape>: ViewModifier {
    let shape: S

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: shape)
        } else {
            content
                .background(.regularMaterial, in: shape)
                .overlay(shape.stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.15), radius: 10, y: 3)
        }
    }
}

/// iOS 26 zeichnet oben an Scroll-Ansichten einen Rand-Effekt (Unschärfe mit
/// Kante unter der Statusleiste), auch wenn die Navigationsleiste ausgeblendet
/// ist. Über der Liste liegen nur schwebende Knöpfe und der eigene Verlauf
/// hinter der Statusleiste, daher den Effekt oben abschalten.
private struct HidesTopScrollEdgeEffect: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.scrollEdgeEffectHidden(true, for: .top)
        } else {
            content
        }
    }
}

extension View {
    func hidesTopScrollEdgeEffect() -> some View { modifier(HidesTopScrollEdgeEffect()) }
    func floatingGlassCircle() -> some View { modifier(FloatingGlass(shape: Circle())) }
    func floatingGlassCapsule() -> some View { modifier(FloatingGlass(shape: Capsule())) }
}

// MARK: – Untere Leiste: Medienart + Kategorie

struct CardViewBottomBar: View {
    let viewModel: ArticlesViewModel
    /// Tag-Knopf rechts: öffnet die Tag-Liste (`TagNavigationSheet`).
    let onTags: () -> Void
    /// Akzentfarbe des Nutzers (Erscheinungsbild), wie Fortschrittsbalken und Platzhalter.
    @AppStorage("merlin_accent_progress_color") private var accentColorHex: String = "#FF3B30"

    private var accent: Color { Color(hexString: accentColorHex) ?? .accentColor }

    private var groups: [ContentGroup] {
        CredentialsStore.shared.supportsNextcloudOnlyFeatures
            ? [.pages, .videos, .audio, .files]
            : [.pages, .videos, .audio]
    }

    var body: some View {
        VStack(spacing: 8) {
            // Gewählter Tag als eigene Kapsel über der Leiste, damit die
            // Leiste selbst nicht zu voll wird.
            if let tagName = viewModel.selectedTagName {
                tagChip(tagName)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            bar
        }
        .animation(.easeInOut(duration: 0.2), value: viewModel.selectedTagId)
    }

    private func tagChip(_ name: String) -> some View {
        HStack(spacing: 0) {
            Button(action: onTags) {
                HStack(spacing: 6) {
                    Image(systemName: "tag.fill")
                        .foregroundStyle(accent)
                    Text(name)
                        .lineLimit(1)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .padding(.leading, 14)
                .padding(.trailing, 6)
                .frame(height: 36)
                .contentShape(Capsule())
            }
            Button {
                Task { await viewModel.selectTag(nil) }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 34, height: 36)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(L("navigationMenu.clearTagFilter"))
        }
        .buttonStyle(.plain)
        .floatingGlassCapsule()
        // Rechts daneben sitzt ggf. der Nach-oben-Knopf.
        .padding(.horizontal, 68)
    }

    private var bar: some View {
        HStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(groups, id: \.self) { group in
                    groupButton(group)
                }
            }

            Rectangle()
                .fill(Color.secondary.opacity(0.35))
                .frame(width: 0.5, height: 26)
                .padding(.horizontal, 4)

            categoryMenu

            Rectangle()
                .fill(Color.secondary.opacity(0.35))
                .frame(width: 0.5, height: 26)
                .padding(.horizontal, 2)

            Button(action: onTags) {
                Image(systemName: viewModel.selectedTagId != nil ? "tag.fill" : "tag")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(viewModel.selectedTagId != nil ? accent : Color.primary)
                    .frame(width: 40, height: 40)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("navigationMenu.tagsHeader"))
        }
        .padding(3)
        .floatingGlassCapsule()
    }

    // MARK: Medienart

    private func groupButton(_ group: ContentGroup) -> some View {
        // In der Tag-Ansicht zählt die Medienart nicht (der Tag zeigt alles),
        // daher ist dann keine hervorgehoben.
        let isActive = viewModel.selectedTagId == nil && viewModel.selectedFilter.group == group
        return Button {
            select(group)
        } label: {
            Image(systemName: group.pickerSymbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(isActive ? Color.white : Color.primary)
                .frame(width: 40, height: 40)
                .background {
                    if isActive { Circle().fill(accent) }
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(group.pickerLabel)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    /// Wechselt die Medienart und behält die Unteransicht (z. B. Ungelesen);
    /// gibt es sie dort nicht (Dateien haben kein „Weiter…“), dann Ungelesen.
    private func select(_ group: ContentGroup) {
        guard viewModel.selectedTagId != nil || viewModel.selectedFilter.group != group else { return }
        let kind = viewModel.selectedFilter.kind
        let candidates = ArticleFilter.allCases.filter { $0.group == group }
        guard let target = candidates.first(where: { $0.kind == kind })
                ?? candidates.first(where: { $0.kind == .unread }) else { return }
        apply(target)
    }

    // MARK: Kategorie

    private var categoryMenu: some View {
        Menu {
            ForEach(ArticleFilter.allCases.filter { $0.group == viewModel.selectedFilter.group }) { filter in
                let isSelected = viewModel.selectedTagId == nil && viewModel.selectedFilter == filter
                Button {
                    apply(filter)
                } label: {
                    Label(filterLabel(filter), systemImage: isSelected ? "checkmark" : filter.systemImage)
                }
            }
            if viewModel.selectedTagId != nil {
                Divider()
                Button {
                    Task { await viewModel.selectTag(nil) }
                } label: {
                    Label(L("navigationMenu.clearTagFilter"), systemImage: "xmark.circle")
                }
            }
        } label: {
            HStack(spacing: 6) {
                // In der Tag-Ansicht gilt die Unteransicht nicht (der Tag zeigt
                // alles, siehe Kapsel darüber), daher abgeblendet.
                Text(viewModel.selectedFilter.label)
                    .font(.headline)
                    .lineLimit(1)
                    .opacity(viewModel.selectedTagId != nil ? 0.45 : 1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(.primary)
            .padding(.leading, 8)
            .padding(.trailing, 8)
            .frame(height: 40)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func apply(_ filter: ArticleFilter) {
        viewModel.selectedTagId = nil
        viewModel.selectedFilter = filter
        Task { await viewModel.load() }
    }

    private func filterLabel(_ filter: ArticleFilter) -> String {
        // „Weiter…“ hat keine Server-Zählung.
        let group = viewModel.counts[filter.group]
        let count: Int
        switch filter.kind {
        case .unread:    count = group.unread
        case .favorites: count = group.favorites
        case .archive:   count = group.archived
        case .continue:  return filter.label
        }
        return String(format: L("navigationMenu.filterWithCount"), filter.label, count)
    }
}

private extension ContentGroup {
    var pickerSymbol: String {
        switch self {
        case .pages:  return "doc.text"
        case .videos: return "play.rectangle"
        case .audio:  return "headphones"
        case .files:  return "folder"
        }
    }

    var pickerLabel: String {
        switch self {
        case .pages:  return L("navigationMenu.tab.text")
        case .videos: return L("navigationMenu.tab.video")
        case .audio:  return L("navigationMenu.tab.audio")
        case .files:  return L("navigationMenu.tab.files")
        }
    }
}
