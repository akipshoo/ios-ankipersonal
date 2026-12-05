import SwiftUI
import WebKit
import UniformTypeIdentifiers
import AnkiSync

struct CardWebView: UIViewRepresentable {
    let html: String
    var onGesture: (String) -> Void = { _ in }
    var onOcclusionReady: (String) -> Void = { _ in }
    @AppStorage("reviewGestures") private var gesturesEnabled = true
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("clozeColorLight") private var lightHex = ClozeColor.lightDefault
    @AppStorage("clozeColorDark") private var darkHex = ClozeColor.darkDefault

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.setURLSchemeHandler(CardMediaHandler(), forURLScheme: "anki-media")
        config.userContentController.add(context.coordinator, name: "imageOcclusionState")
        if let url = Bundle.main.url(forResource: "image-occlusion", withExtension: "js"),
           let script = try? String(contentsOf: url, encoding: .utf8) {
            config.userContentController.addUserScript(WKUserScript(
                source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: true
            ))
        }

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.showsVerticalScrollIndicator = false
        webView.navigationDelegate = context.coordinator
        context.coordinator.webView = webView
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap(_:)))
        tap.cancelsTouchesInView = false
        tap.delegate = context.coordinator
        webView.addGestureRecognizer(tap)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        let clozeHex = colorScheme == .dark
            ? ClozeColor.validated(darkHex, fallback: ClozeColor.darkDefault)
            : ClozeColor.validated(lightHex, fallback: ClozeColor.lightDefault)
        context.coordinator.onGesture = onGesture
        context.coordinator.onOcclusionReady = onOcclusionReady
        context.coordinator.gesturesEnabled = gesturesEnabled
        context.coordinator.html = html
        context.coordinator.clozeHex = clozeHex
        webView.backgroundColor = colorScheme == .dark ? .black : .systemBackground
        if context.coordinator.started {
            context.coordinator.render()
            return
        }
        context.coordinator.started = true
        let occlusionCSS = Bundle.main.url(forResource: "image-occlusion", withExtension: "css")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        let styledHTML = """
        <!DOCTYPE html>
        <html>
        <head>
        <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
        <style>
            body {
                font-family: -apple-system, system-ui;
                font-size: 18px;
                line-height: 1.5;
                color: #f5f5f5;
                background: transparent !important;
                padding: 16px;
                margin: 0;
                text-align: center;
                display: flex;
                align-items: center;
                justify-content: center;
                min-height: 80vh;
            }
            .anki-card-content {
                max-width: 600px;
                width: 100%;
                background: transparent !important;
            }
            hr { border: none; border-top: 1px solid rgba(255,255,255,0.2); margin: 16px 0; }
            img { max-width: 100%; height: auto; border-radius: 8px; }
            \(occlusionCSS)
            /* Never expose an unmasked image while the renderer is loading or failed. */
            #image-occlusion-container:not(.io-ready) { visibility: hidden; }
            @media (prefers-color-scheme: light) {
                body { color: #1a1a1a; }
                hr { border-top-color: rgba(0,0,0,0.2); }
            }
        </style>
        </head>
        <body><div class="anki-card-content"></div>
        <style id="cloze-color"></style>
        </body>
        </html>
        """
        webView.loadHTMLString(styledHTML, baseURL: URL(string: "anki-media://localhost/"))
    }

    final class Coordinator: NSObject, WKNavigationDelegate, UIGestureRecognizerDelegate, WKScriptMessageHandler {
        weak var webView: WKWebView?
        var html = ""
        var clozeHex = ""
        var started = false
        var ready = false
        var gesturesEnabled = true
        var onGesture: (String) -> Void = { _ in }
        var onOcclusionReady: (String) -> Void = { _ in }
        private var renderToken = 0
        private var displayedHTML: String?
        private var displayedColor: String?

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            ready = true
            render()
        }
        func render() {
            guard ready, let webView,
                  displayedHTML != html || displayedColor != clozeHex else { return }
            let changed = displayedHTML != html
            if changed { renderToken += 1 }
            let data = try? JSONSerialization.data(withJSONObject: [
                "html": html, "color": clozeHex, "changed": changed, "token": String(renderToken)
            ])
            guard let data, let json = String(data: data, encoding: .utf8) else { return }
            displayedHTML = html
            displayedColor = clozeHex
            webView.evaluateJavaScript("""
                (() => {
                    const content = \(json);
                    if (content.changed) {
                        const root = document.querySelector('.anki-card-content');
                        window.anki?.imageOcclusion?.reset();
                        root.dataset.renderToken = content.token;
                        root.innerHTML = content.html;
                        window.anki?.imageOcclusion?.prepare();
                        root.querySelectorAll('script').forEach(old => {
                            const script = document.createElement('script');
                            for (const attr of old.attributes) script.setAttribute(attr.name, attr.value);
                            script.textContent = old.textContent;
                            old.replaceWith(script);
                        });
                        window.scrollTo(0, 0);
                    }
                    document.getElementById('cloze-color').textContent =
                        '.cloze { color: #' + content.color + ' !important; }';
                })()
                """, completionHandler: nil)
        }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let state = message.body as? [String: Any],
                  state["token"] as? String == String(renderToken),
                  state["state"] as? String == "ready" else { return }
            onOcclusionReady(html)
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            true
        }
        @objc func tap(_ recognizer: UITapGestureRecognizer) {
            guard let webView, webView.bounds.width > 0 else { return }
            let fraction = recognizer.location(in: webView).x / webView.bounds.width
            let action = fraction <= 0.2 ? "again" : (fraction >= 0.8 ? "good" : "reveal")
            handle(recognizer, action: action)
        }
        private func handle(_ recognizer: UIGestureRecognizer, action: String) {
            guard gesturesEnabled, let webView else { return }
            let originalHTML = html
            let point = recognizer.location(in: webView)
            // Let links, form controls, audio controls and editable fields handle their own taps.
            webView.evaluateJavaScript("""
                Boolean(document.elementFromPoint(\(point.x), \(point.y))?.closest(
                    'a,button,input,textarea,select,audio,video,[contenteditable],.no-review-gesture'))
                """) { [weak self] result, _ in
                    guard let self, self.html == originalHTML, (result as? Bool) == false else { return }
                    self.onGesture(action)
                }
        }
    }
}

/// Resolves the relative filenames in Anki templates against the synced media folder.
private final class CardMediaHandler: NSObject, WKURLSchemeHandler {
    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        do {
            guard let url = urlSchemeTask.request.url,
                  url.scheme == "anki-media", url.host == "localhost" else {
                throw URLError(.badURL)
            }
            let root = ProfileStore.directory(for: ProfileStore.active)
                .appendingPathComponent("media", isDirectory: true)
                .resolvingSymlinksInPath()
            // URL.path decodes percent-escaped spaces, Unicode and punctuation once.
            let file = root.appendingPathComponent(url.path)
                .standardizedFileURL.resolvingSymlinksInPath()
            guard file.path.hasPrefix(root.path + "/") else {
                throw URLError(.noPermissionsToReadFile)
            }
            let data = try Data(contentsOf: file)
            let mimeType = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType
                ?? "application/octet-stream"
            urlSchemeTask.didReceive(URLResponse(
                url: url, mimeType: mimeType, expectedContentLength: data.count,
                textEncodingName: nil
            ))
            urlSchemeTask.didReceive(data)
            urlSchemeTask.didFinish()
        } catch {
            urlSchemeTask.didFailWithError(error)
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {
        // Files are delivered synchronously, so there is no pending task to cancel.
    }
}
