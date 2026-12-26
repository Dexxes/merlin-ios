import SwiftUI

// MARK: – Tag-Baum zum Navigieren

/// Tags als Baum: Unter-Tags eingerückt, Eltern-Tags mit eigenem Pfeil zum
/// Auf-/Zuklappen. Ein Tag zeigt auch die Artikel seiner Unter-Tags. Lange
/// drücken → „Umbenennen…“, „Verschieben nach…“ oder „Tag löschen“. Darunter „Tag-Filter
/// aufheben“, solange ein Tag gewählt ist.
///
/// Genutzt vom Tag-Sheet
/// der Kartenansicht (`TagNavigationSheet`).
struct TagNavigationList: View {
    let viewModel: ArticlesViewModel
    /// Einrückung der „Tag-Filter aufheben“-Zeile wie im Seitenmenü.
    var indentClearRow: Bool = false
    /// Nach Auswahl eines Tags oder Aufheben des Filters (Menü/Sheet schließen).
    let onSelect: () -> Void

    /// Aufgeklappte Eltern-Tags (verschachtelte Tags), kommagetrennte Ids.
    @AppStorage("merlinExpandedTagIds") private var expandedTagIdsRaw: String = ""
    /// Tag, dessen „Verschieben nach…“-Sheet offen ist (Kontextmenü am Tag).
    @State private var tagToMove: Tag? = nil
    /// Tag, dessen Löschen gerade bestätigt werden soll.
    @State private var tagToDelete: Tag? = nil
    /// Tag, dessen „Umbenennen…“-Alert offen ist.
    @State private var tagToRename: Tag? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(visibleTagRows) { row in
                tagRow(row)
            }
            if viewModel.selectedTagId != nil {
                Button {
                    Task { await viewModel.selectTag(nil) }
                    onSelect()
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "xmark.circle")
                            .font(.system(size: 18, weight: .regular))
                            .frame(width: 24, alignment: .center)
                        Text(L("navigationMenu.clearTagFilter"))
                            .font(.body)
                        Spacer()
                    }
                    .foregroundStyle(.red)
                    .padding(.leading, indentClearRow ? 40 : 20)
                    .padding(.trailing, 20)
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .onAppear { expandAncestorsOfSelectedTag() }
        .sheet(item: $tagToMove) { tag in
            MoveTagSheet(tag: tag, tree: viewModel.tagTree) { parentId in
                Task { await viewModel.moveTag(tag.id, under: parentId) }
                if let parentId { setExpanded(parentId, true) }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .renameTagAlert(tag: $tagToRename, viewModel: viewModel)
        .confirmationDialog(
            L("navigationMenu.deleteTag.title"),
            isPresented: Binding(
                get: { tagToDelete != nil },
                set: { if !$0 { tagToDelete = nil } }
            ),
            titleVisibility: .visible,
            presenting: tagToDelete
        ) { tag in
            Button(L("common.delete"), role: .destructive) {
                Task { await viewModel.deleteTag(tag) }
            }
            Button(L("common.cancel"), role: .cancel) {}
        } message: { tag in
            Text(String(format: L("navigationMenu.deleteTag.message"), tag.name))
        }
    }

    private var expandedTagIds: Set<Int> {
        Set(expandedTagIdsRaw.split(separator: ",").compactMap { Int($0) })
    }

    private func setExpanded(_ tagId: Int, _ expanded: Bool) {
        var ids = expandedTagIds
        if expanded { ids.insert(tagId) } else { ids.remove(tagId) }
        expandedTagIdsRaw = ids.sorted().map(String.init).joined(separator: ",")
    }

    /// Der gewählte Tag bleibt sichtbar: seine Eltern-Tags aufklappen.
    private func expandAncestorsOfSelectedTag() {
        guard let selected = viewModel.selectedTagId else { return }
        let byId = Dictionary(viewModel.allTags.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var seen: Set<Int> = [selected]
        var parent = byId[selected]?.parentId
        while let id = parent, seen.insert(id).inserted {
            if !expandedTagIds.contains(id) { setExpanded(id, true) }
            parent = byId[id]?.parentId
        }
    }

    private var visibleTagRows: [TagTree.Row] {
        let tree = viewModel.tagTree
        let expanded = expandedTagIds
        let collapsed = Set(viewModel.allTags.map(\.id).filter { !expanded.contains($0) })
        return tree.rows(collapsed: collapsed)
    }

    private func tagRow(_ row: TagTree.Row) -> some View {
        let tag = row.tag
        let isSelected = viewModel.selectedTagId == tag.id
        let isExpanded = expandedTagIds.contains(tag.id)
        let tint: Color? = isSelected ? .accentColor : nil
        return HStack(spacing: 0) {
            // Pfeil zum Auf-/Zuklappen; bei Tags ohne Kinder nur Platzhalter,
            // damit Symbole und Namen untereinander stehen.
            Group {
                if row.hasChildren {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { setExpanded(tag.id, !isExpanded) }
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(isExpanded ? 90 : 0))
                            .frame(width: 28, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isExpanded ? L("navigationMenu.collapseSubTags") : L("navigationMenu.expandSubTags"))
                } else {
                    Color.clear.frame(width: 28, height: 1)
                }
            }
            .padding(.leading, 12 + CGFloat(row.depth) * 20)

            Button {
                Task { await viewModel.selectTag(tag.id) }
                onSelect()
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: isSelected ? "tag.fill" : "tag")
                        .font(.system(size: 18, weight: .regular))
                        .foregroundStyle(tint ?? .primary)
                        .frame(width: 24, alignment: .center)
                    Text(tag.name)
                        .font(.body)
                        .foregroundStyle(tint ?? .primary)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.trailing, 20)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .contextMenu {
            Button {
                tagToRename = tag
            } label: {
                Label(L("navigationMenu.renameTagAction"), systemImage: "pencil")
            }
            Button {
                tagToMove = tag
            } label: {
                Label(L("navigationMenu.moveTag"), systemImage: "folder")
            }
            Button(role: .destructive) {
                tagToDelete = tag
            } label: {
                Label(L("navigationMenu.deleteTagAction"), systemImage: "trash")
            }
        }
    }

}

// MARK: – Tag-Sheet der Kartenansicht

/// Öffnet sich über den Tag-Knopf in der unteren Glas-Leiste der Kartenansicht.
struct TagNavigationSheet: View {
    let viewModel: ArticlesViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                if viewModel.allTags.isEmpty {
                    Text(L("cardView.tags.empty"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                } else {
                    TagNavigationList(viewModel: viewModel) { dismiss() }
                        .padding(.vertical, 8)
                }
            }
            .navigationTitle(L("navigationMenu.tagsHeader"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("common.close")) { dismiss() }
                }
            }
        }
    }
}
