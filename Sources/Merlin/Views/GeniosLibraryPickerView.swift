import SwiftUI
#if canImport(MerlinShared)
import MerlinShared
#endif

/// Bibliotheken mit GENIOS eBib zum Anhaken, mit Suche; die angehakten stehen oben.
/// Aufgerufen aus `SiteCredentialsView` und aus der App-Tour.
struct GeniosLibraryPickerView: View {
    private let store = GeniosLibraryStore.shared
    @State private var query = ""
    /// Beim Öffnen Angehaktes steht oben. Fest, damit beim Antippen keine Zeile wegspringt.
    @State private var pinned: Set<String> = []

    private var matches: [GeniosLibrary] {
        let needle = query.trimmingCharacters(in: .whitespaces)
        let found = needle.isEmpty
            ? store.libraries
            : store.libraries.filter { $0.name.localizedStandardContains(needle) }
        return found.filter { pinned.contains($0.id) } + found.filter { !pinned.contains($0.id) }
    }

    var body: some View {
        List {
            Section {
                ForEach(matches) { library in
                    let selected = store.selectedIDs.contains(library.id)
                    Button {
                        store.toggle(library.id)
                    } label: {
                        HStack {
                            Text(library.name)
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                        }
                    }
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                if matches.isEmpty {
                    Text(L("genios.noLibraryFound"))
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text(L("genios.hint"))
                    .textCase(nil)
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: L("genios.searchPrompt"))
        .navigationTitle(L("genios.title"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            pinned = Set(store.selectedIDs)
            await store.refresh()
        }
    }
}
