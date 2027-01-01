import SwiftUI
import WebKit

/// Daten für `Resources/leaflet/stats-map.js`.
struct StatsMapData: Encodable, Equatable {
    struct Spot: Encodable, Equatable {
        let lat, lon: Double
        let total: Int
        let title, detail: String
    }

    struct Named: Encodable, Equatable {
        let lat, lon: Double
        let radius: Int
        let name: String
    }

    let spots: [Spot]
    let named: [Named]
}

/// OpenStreetMap-Karte mit Leaflet in einer WKWebView. Die Kacheln verlangen eine eigene Kennung
/// und keinen Referer (ohne Basis-URL sendet die WebView keinen).
struct StatsMap: UIViewRepresentable {
    let data: StatsMapData

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let view = WKWebView()
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        view.customUserAgent = "Merlin-iOS/\(version) (+https://github.com/Dexxes/merlin-ios)"
        view.navigationDelegate = context.coordinator
        view.scrollView.isScrollEnabled = false
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        guard context.coordinator.shown != data else { return }
        context.coordinator.shown = data
        view.loadHTMLString(html, baseURL: nil)
    }

    /// Alles liegt im Bundle; aus dem Netz kommen nur die Kacheln.
    private var html: String {
        func resource(_ name: String, _ type: String) -> String {
            Bundle.module.url(forResource: name, withExtension: type)
                .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        }
        // "<" maskieren, damit kein Ortsname das Script-Element beenden kann.
        let json = (try? JSONEncoder().encode(data))
            .map { String(decoding: $0, as: UTF8.self).replacingOccurrences(of: "<", with: "\\u003c") }
            ?? #"{"spots":[],"named":[]}"#
        return """
        <!DOCTYPE html><html><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1, user-scalable=no">
        <style>\(resource("leaflet", "css")) html,body,#map{height:100%;margin:0}</style></head>
        <body><div id="map"></div>
        <script>\(resource("leaflet-src", "js"))</script><script>\(resource("stats-map", "js"))</script>
        <script>drawStatsMap(\(json))</script></body></html>
        """
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var shown: StatsMapData?

        /// Der Link auf openstreetmap.org/copyright öffnet in Safari.
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard action.navigationType == .linkActivated, let url = action.request.url else { return .allow }
            await UIApplication.shared.open(url)
            return .cancel
        }
    }
}
