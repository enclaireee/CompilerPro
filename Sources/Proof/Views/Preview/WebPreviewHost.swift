import AppKit
import Foundation
import WebKit

/// Serves bundled JS/CSS/fonts to the preview WebViews through a private URL scheme,
/// keeping memory-mapped assets cached across preview instances.
final class WebAssetSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "proof-asset"
    private let root: URL?
    private static var cache: [String: Data] = [:]
    private static let cacheLock = NSLock()

    init(root: URL?) {
        self.root = root
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url,
              let root,
              url.scheme == Self.scheme else {
            urlSchemeTask.didFailWithError(URLError(.badURL))
            return
        }
        let relative = url.path.hasPrefix("/") ? String(url.path.dropFirst()) : url.path
        let file = root.appendingPathComponent(relative).standardizedFileURL
        let rootPath = root.standardizedFileURL.path
        guard file.path.hasPrefix(rootPath + "/"), !relative.contains("..") else {
            urlSchemeTask.didFailWithError(URLError(.noPermissionsToReadFile))
            return
        }
        Self.cacheLock.lock()
        let cached = Self.cache[file.path]
        Self.cacheLock.unlock()
        guard let data = cached ?? (try? Data(contentsOf: file, options: .alwaysMapped)) else {
            urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        if cached == nil {
            Self.cacheLock.lock()
            Self.cache[file.path] = data
            Self.cacheLock.unlock()
        }
        let response = HTTPURLResponse(
            url: url,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: [
                "Content-Type": Self.mimeType(for: file.pathExtension),
                "Content-Length": String(data.count),
                "Access-Control-Allow-Origin": "*",
                "Cache-Control": "max-age=86400"
            ]
        ) ?? URLResponse(url: url, mimeType: Self.mimeType(for: file.pathExtension),
                         expectedContentLength: data.count, textEncodingName: nil)
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}

    static func mimeType(for extensionName: String) -> String {
        switch extensionName.lowercased() {
        case "js": return "text/javascript"
        case "css": return "text/css"
        case "woff2": return "font/woff2"
        case "woff": return "font/woff"
        case "ttf": return "font/ttf"
        case "svg": return "image/svg+xml"
        case "png": return "image/png"
        case "json": return "application/json"
        default: return "application/octet-stream"
        }
    }
}

enum BundledWebAssets {
    static let resourcesURL: URL? = {
        Bundle.module.resourceURL?.appendingPathComponent("Resources", isDirectory: true)
    }()

    static let baseURL = URL(string: "\(WebAssetSchemeHandler.scheme)://bundle/")!

    static func url(_ name: String) -> String {
        baseURL.appendingPathComponent(name).absoluteString
    }

    static var katexCSSURL: String { url("katex.min.css") }
    static var katexJSURL: String { url("katex.min.js") }
    static var markdownItURL: String { url("markdown-it.umd.min.js") }
    static var mermaidURL: String { url("mermaid.min.js") }

    private static var templateCache: [String: String] = [:]
    private static let templateLock = NSLock()

    static func renderTemplate(named name: String, replacements: [String: String]) -> String {
        templateLock.lock()
        let cached = templateCache[name]
        templateLock.unlock()

        let raw: String
        if let cached {
            raw = cached
        } else if let url = resourcesURL?.appendingPathComponent("preview/\(name)"),
                  let loaded = try? String(contentsOf: url, encoding: .utf8) {
            templateLock.lock()
            templateCache[name] = loaded
            templateLock.unlock()
            raw = loaded
        } else {
            return "<!doctype html><html><body>Missing preview template \(name)</body></html>"
        }

        var output = raw
        for (key, value) in replacements {
            output = output.replacingOccurrences(of: "{{\(key)}}", with: value)
        }
        return output
    }
}

/// Forwards script messages so the user content controller never retains the coordinator.
@MainActor
private final class WeakScriptMessageProxy: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?

    init(_ target: WKScriptMessageHandler) {
        self.target = target
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

/// Base coordinator for the preview web views: builds a hardened WKWebView, allows only the
/// page load it starts itself and cancels every other navigation (link clicks are routed to `linkActivated`).
@MainActor
class WebPreviewCoordinator: NSObject, WKNavigationDelegate {
    weak var webView: WKWebView?
    private(set) var isLoaded = false
    private var allowsNextLoad = false
    fileprivate var allowsEval = false

    func makeWebView(messageHandlerName: String? = nil, allowEval: Bool = false) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.setURLSchemeHandler(WebAssetSchemeHandler(root: BundledWebAssets.resourcesURL),
                                  forURLScheme: WebAssetSchemeHandler.scheme)
        if let messageHandlerName, let handler = self as? WKScriptMessageHandler {
            config.userContentController.add(WeakScriptMessageProxy(handler), name: messageHandlerName)
        }
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.setValue(false, forKey: "drawsBackground")
        webView.navigationDelegate = self
        self.webView = webView
        self.allowsEval = allowEval
        return webView
    }

    func load(html: String, baseURL: URL?) {
        isLoaded = false
        allowsNextLoad = true
        webView?.loadHTMLString(html, baseURL: baseURL)
    }

    func teardown() {
        guard let webView else { return }
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.configuration.userContentController.removeAllScriptMessageHandlers()
    }

    func didLoad() {}
    func linkActivated(_ url: URL) {}

    /// CSP for every host page: only our nonce-tagged inline script and bundled `proof-asset:` files may run.
    static func contentSecurityPolicyMeta(nonce: String, allowEval: Bool = false) -> String {
        let eval = allowEval ? " 'unsafe-eval'" : ""
        return "<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; script-src 'nonce-\(nonce)' proof-asset:\(eval); style-src 'unsafe-inline' proof-asset:; img-src data: blob: file: proof-asset:; media-src data: blob: file: proof-asset:; font-src data: proof-asset:; frame-src 'none'; object-src 'none'; form-action 'none'; base-uri 'none'\">"
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
    ) {
        if allowsNextLoad && navigationAction.navigationType == .other {
            allowsNextLoad = false
            decisionHandler(.allow)
            return
        }
        decisionHandler(.cancel)
        if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url {
            linkActivated(url)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoaded = true
        didLoad()
    }
}
