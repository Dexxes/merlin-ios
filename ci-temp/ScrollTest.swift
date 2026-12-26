import SwiftUI

@main struct ScrollTestApp: App {
    var body: some Scene { WindowGroup { Harness() } }
}

final class Box { var offset: CGFloat = 0 }

struct Harness: View {
    @State private var card = true
    private let box = Box()
    var body: some View {
        ScrollViewReader { proxy in
            List {
                ForEach(0..<200, id: \.self) { i in
                    if card {
                        RoundedRectangle(cornerRadius: 14).fill(.gray)
                            .frame(height: CGFloat(180 + (i * 67) % 190))
                            .overlay(Text("\(i)"))
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .listRowInsets(EdgeInsets())
                            .listRowSeparator(.hidden)
                    } else {
                        Button {} label: {
                            Text(String(repeating: "Zeile \(i) ", count: 1 + (i * 7) % 12))
                        }.buttonStyle(.plain)
                    }
                }
            }
            .id(card)
            .listStyle(.plain)
            .contentMargins(.top, 52, for: .scrollContent)
            .contentMargins(.bottom, 72, for: .scrollContent)
            .onScrollGeometryChange(for: CGFloat.self) { g in
                g.contentOffset.y + g.contentInsets.top
            } action: { _, o in box.offset = o }
            .task {
                for mode in [true, false] {
                    card = mode
                    try? await Task.sleep(for: .seconds(2))
                    for target in [3, 25, 60, 150, 199] {
                        proxy.scrollTo(target, anchor: .center)
                        try? await Task.sleep(for: .seconds(1))
                        let before = box.offset
                        withAnimation { proxy.scrollTo(0, anchor: .top) }
                        try? await Task.sleep(for: .seconds(3))
                        print("RESULT card=\(mode) from=\(target) before=\(Int(before)) after=\(box.offset)")
                    }
                }
                exit(0)
            }
        }
    }
}
