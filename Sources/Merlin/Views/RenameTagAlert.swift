import SwiftUI

/// „Umbenennen…“ für einen Tag (langes Drücken in der Tag-Liste): fragt den
/// neuen Namen ab; Fehler (z. B. Name schon vergeben) folgen als eigener Alert.
struct RenameTagAlert: ViewModifier {
    @Binding var tag: Tag?
    let viewModel: ArticlesViewModel

    @State private var name = ""
    @State private var errorMessage: String?

    func body(content: Content) -> some View {
        content
            .alert(L("navigationMenu.renameTag.title"), isPresented: Binding(
                get: { tag != nil },
                set: { if !$0 { tag = nil } }
            ), presenting: tag) { target in
                TextField(L("fileRename.placeholder"), text: $name)
                    .autocorrectionDisabled()
                Button(L("common.cancel"), role: .cancel) {}
                Button(L("fileRename.confirm")) {
                    let newName = name
                    Task { errorMessage = await viewModel.renameTag(target, to: newName) }
                }
            }
            .onChange(of: tag?.id) { _, _ in
                name = tag?.name ?? ""
            }
            .alert(L("fileRename.errorTitle"), isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button(L("common.ok"), role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
    }
}

extension View {
    func renameTagAlert(tag: Binding<Tag?>, viewModel: ArticlesViewModel) -> some View {
        modifier(RenameTagAlert(tag: tag, viewModel: viewModel))
    }
}
