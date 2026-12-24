import SwiftUI
import WebKit

// MARK: – State passed from ArticleReaderView

struct YouTubePlayerState: Identifiable {
    let id = UUID()
    let videoId: String
    let startSeconds: Int?
    /// Gesetzt, wenn die Position gemerkt werden soll (das Video ist der Artikel selbst).
    let articleId: Int?
    /// Frame der angetippten Vorschaukarte im Koordinatensystem des Reader-WebViews.
    /// Ändert sich bei Layoutänderungen (Bilder laden nach, Drehen), daher `var`.
    var rect: CGRect
}

// MARK: – Inline YouTube player
//
// Loads YoutubeEmbedController's proxy page (server-side, see its docblock)
// via a TOP-LEVEL WKWebView navigation — its own window, no parent frame —
// instead of embedding the YouTube <iframe> inside the article reader's
// file://-origin WKWebView. ArticleReaderView legt diese View als Overlay
// exakt über die angetippte Vorschaukarte, das Video spielt so direkt im
// Artikel statt in einem eigenen Screen.
//
// Why not just embed it inline in the page? Two approaches were tried and both failed
// silently:
//   1. A YouTube <iframe> nested directly in the reader's file:// document:
//      breaks with "Error 153" (no valid https origin/referrer for the
//      player to validate).
//   2. A proxy <iframe> (real https origin) nested INSIDE the reader's
//      file:// document: WKWebView doesn't reliably honour CSP
//      frame-ancestors for a file:// parent — the frame just renders blank,
//      no error at all.
// A top-level navigation has no parent frame whatsoever, so
// X-Frame-Options/frame-ancestors never come into play, and the proxy
// page's own referrerpolicy on its inner YouTube <iframe> is respected
// normally since there's no file:// ancestor confusing things.
struct YouTubePlayerView: View {
    let state: YouTubePlayerState

    var body: some View {
        ZStack {
            Color.black

            if let url = Self.embedURL(for: state) {
                YouTubeWebView(url: url, articleId: state.articleId)
            } else {
                // Kein konfigurierter Server – rewriteYouTubeEmbeds() prüft
                // denselben Guard schon vor der Platzhalter-Erzeugung, sollte
                // hier also praktisch nie greifen.
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.title2)
                        .foregroundStyle(.white.opacity(0.8))
                    Text(L("youtube.serverNotConfigured"))
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.8))
                }
            }
        }
        // Neues Video = neue WebView (siehe YouTubeWebView.updateUIView).
        .id(state.id)
    }

    private static func embedURL(for state: YouTubePlayerState) -> URL? {
        let store = CredentialsStore.shared
        guard store.isConfigured else { return nil }

        // merlin-server hat (noch) keinen YoutubeEmbedController-Analog. Statt
        // das Feature dafür auszublenden, wird die YouTube-Embed-Seite bei
        // Standalone-Backends direkt top-level geladen (ohne Proxy-Umweg) -
        // funktioniert genauso gut, weil laut YouTubePlayerView-Docblock schon
        // die Top-Level-Navigation selbst (ohne Elternframe) das ursprüngliche
        // file://-Origin-Problem löst; der Proxy fügte nur eine zusätzliche,
        // hier unnötige Origin-Bestätigungsebene hinzu.
        guard store.supportsNextcloudOnlyFeatures else {
            var components = URLComponents(string: "https://www.youtube-nocookie.com/embed/\(state.videoId)")
            var items = [
                URLQueryItem(name: "controls", value: "1"),
                URLQueryItem(name: "modestbranding", value: "1"),
                URLQueryItem(name: "playsinline", value: "1"),
                URLQueryItem(name: "rel", value: "0"),
                URLQueryItem(name: "autoplay", value: "1"),
            ]
            if let start = state.startSeconds {
                items.append(URLQueryItem(name: "start", value: String(start)))
            }
            components?.queryItems = items
            return components?.url
        }

        var components = URLComponents(string: "\(store.nextcloudUrl)/index.php/apps/merlin/api/youtube-embed")
        var items = [URLQueryItem(name: "v", value: state.videoId)]
        if let start = state.startSeconds {
            items.append(URLQueryItem(name: "t", value: String(start)))
        }
        components?.queryItems = items
        return components?.url
    }
}

// MARK: – Top-level WKWebView (its own window, no parent frame, no file:// origin)

private struct YouTubeWebView: UIViewRepresentable {
    let url: URL
    let articleId: Int?

    func makeCoordinator() -> Coordinator { Coordinator(articleId: articleId) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        // playsinline=1 (siehe YoutubeEmbedController) erwartet ein WebView,
        // das Inline-Wiedergabe zulässt statt jeden Videostart in einen
        // nativen Vollbildplayer zu zwingen.
        config.allowsInlineMediaPlayback = true
        // Autoplay: der Nutzer hat die Vorschaukarte bereits angetippt.
        config.mediaTypesRequiringUserActionForPlayback = []
        if articleId != nil {
            // Auch in Unterframes: der Player steckt beim Proxy in einem iframe von YouTube.
            config.userContentController.addUserScript(WKUserScript(
                source: Self.positionScript, injectionTime: .atDocumentEnd, forMainFrameOnly: false))
            config.userContentController.add(context.coordinator, name: "mediaPosition")
        }
        let wv = WKWebView(frame: .zero, configuration: config)
        wv.isOpaque = false
        wv.backgroundColor = .black
        wv.scrollView.isScrollEnabled = false
        wv.load(URLRequest(url: url))
        return wv
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "mediaPosition")
        ProgressSyncQueue.media.flush()
    }

    /// Meldet den Stand des `<video>` im YouTube-Player; Werbung läuft im selben Element
    /// und zählt nicht.
    private static let positionScript = #"""
    (function(){
      if(!/(^|\.)youtube(-nocookie)?\.com$/.test(location.hostname))return;
      var last=0;
      function report(event,flush){
        var v=event.target;
        if(v.tagName!=='VIDEO'||document.querySelector('.ad-showing'))return;
        if(!flush&&Math.abs(v.currentTime-last)<5)return;
        last=v.currentTime;
        window.webkit.messageHandlers.mediaPosition.postMessage(
          {position:v.currentTime,duration:isFinite(v.duration)?v.duration:0,flush:flush});
      }
      document.addEventListener('timeupdate',function(e){report(e,false);},true);
      document.addEventListener('pause',function(e){report(e,true);},true);
      document.addEventListener('ended',function(e){report(e,true);},true);
    })();
    """#

    final class Coordinator: NSObject, WKScriptMessageHandler {
        private let articleId: Int?

        init(articleId: Int?) {
            self.articleId = articleId
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let articleId, let body = message.body as? [String: Any],
                  let position = body["position"] as? Double, position > 1 || body["flush"] as? Bool == true
            else { return }
            MediaPositionStore.save(position, duration: body["duration"] as? Double ?? 0,
                                    for: articleId, flush: body["flush"] as? Bool ?? false)
        }
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        // Die URL hängt über state.id (Identifiable) an der Lebensdauer
        // dieser View — bei einem anderen Video erzeugt SwiftUI eine neue
        // View statt diese wiederzuverwenden, ein Reload hier ist also nie nötig.
    }
}
