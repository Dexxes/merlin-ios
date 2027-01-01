import SwiftUI

/// Vorschläge für die Akzentfarbe beim Einrichten; der Standard (`#FF3B30`)
/// steht vorn. Jede andere Farbe gibt es über den Farbwähler.
private let accentColorPresets = ["#FF3B30", "#FF9500", "#34C759", "#007AFF", "#AF52DE", "#FF2D55"]

/// Reihe aus Farbpunkten plus eigenem Farbwähler. Speichert nur lokal; der
/// Aufrufer entscheidet, ob die Farbe an den Server geht.
struct AccentColorChooser: View {
    /// Dieselbe Einstellung wie „Akzentfarbe“ im Erscheinungsbild des Lesemenüs.
    @AppStorage("merlin_accent_progress_color") private var accentColorHex: String = "#FF3B30"
    /// Farbwähler für eine eigene Akzentfarbe (Popover).
    @State private var showPicker = false

    var body: some View {
        HStack(spacing: 8) {
            ForEach(accentColorPresets, id: \.self) { hex in
                presetButton(hex)
            }
            customButton
        }
    }

    private func presetButton(_ hex: String) -> some View {
        let selected = accentColorHex.uppercased() == hex
        return Button {
            setAccentColor(hex)
        } label: {
            Circle()
                .fill(Color(hexString: hex) ?? .red)
                .frame(width: 32, height: 32)
                .padding(3)
                .overlay(Circle().strokeBorder(Color.primary, lineWidth: selected ? 2 : 0))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(colorName(hex))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // Eigener Farbwähler als Popover; der SwiftUI-ColorPicker öffnet ein Sheet
    // von unten, dessen Farbfeld am unteren Rand abgeschnitten war.
    private var customButton: some View {
        let isCustom = !accentColorPresets.contains(accentColorHex.uppercased())
        return Button {
            showPicker = true
        } label: {
            Circle()
                .fill(AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red],
                                      center: .center))
                .frame(width: 32, height: 32)
                .overlay(Circle().fill(Color(hexString: accentColorHex) ?? .red)
                    .padding(8)
                    .opacity(isCustom ? 1 : 0))
                .padding(3)
                .overlay(Circle().strokeBorder(Color.primary, lineWidth: isCustom ? 2 : 0))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("onboarding.accentColor.custom"))
        .accessibilityAddTraits(isCustom ? .isSelected : [])
        .popover(isPresented: $showPicker, arrowEdge: .bottom) {
            AccentColorPickerSheet(
                title: L("onboarding.accentColor.custom"),
                color: UIColor(Color(hexString: accentColorHex) ?? .red),
                onChange: { setAccentColor(Color(uiColor: $0).hexString) },
                onDone: { showPicker = false })
            .frame(minWidth: 320, idealWidth: 360, minHeight: 400, idealHeight: 460)
            .presentationCompactAdaptation(.popover)
        }
    }

    private func colorName(_ hex: String) -> String {
        switch hex {
        case "#FF3B30": return L("articleReader.quote.color.red")
        case "#FF9500": return L("articleReader.pdf.highlight.orange")
        case "#34C759": return L("articleReader.quote.color.green")
        case "#007AFF": return L("articleReader.quote.color.blue")
        case "#AF52DE": return L("articleReader.quote.color.violet")
        default:        return L("articleReader.pdf.highlight.pink")
        }
    }

    private func setAccentColor(_ hex: String) {
        accentColorHex = hex
        PreferencesStore.shared.accentProgressColorHex = hex
    }
}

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
