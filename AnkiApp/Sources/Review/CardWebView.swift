import SwiftUI
import WebKit
import UniformTypeIdentifiers

struct CardWebView: UIViewRepresentable {
    let html: String
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("clozeColorLight") private var lightHex = ClozeColor.lightDefault
    @AppStorage("clozeColorDark") private var darkHex = ClozeColor.darkDefault

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.setURLSchemeHandler(CardMediaHandler(), forURLScheme: "anki-media")

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.showsVerticalScrollIndicator = false
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        let clozeHex = colorScheme == .dark
            ? ClozeColor.validated(darkHex, fallback: ClozeColor.darkDefault)
            : ClozeColor.validated(lightHex, fallback: ClozeColor.lightDefault)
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
            @media (prefers-color-scheme: light) {
                body { color: #1a1a1a; }
                hr { border-top-color: rgba(0,0,0,0.2); }
            }
        </style>
        </head>
        <body><div class="anki-card-content">\(html)</div>
        <style>.cloze { color: #\(clozeHex) !important; }</style>
        </body>
        </html>
        """
        webView.loadHTMLString(styledHTML, baseURL: URL(string: "anki-media://localhost/"))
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
            let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("AnkiCollection/media", isDirectory: true)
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
