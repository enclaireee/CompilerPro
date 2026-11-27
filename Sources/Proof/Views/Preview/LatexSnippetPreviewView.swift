import ProofCore
import SwiftUI
import WebKit

public struct LatexSnippetPreviewView: View {
    public let sourceText: String

    public init(sourceText: String) {
        self.sourceText = sourceText
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "function")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                Text("Snippet Mode — No \\documentclass detected. Rendering live with KaTeX. Add \\documentclass for full PDF + SyncTeX.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(.bar)

            Divider()

            LatexSnippetWebCanvas(blocks: TexService.mathBlocks(text: sourceText))
        }
    }
}

private struct LatexSnippetWebCanvas: NSViewRepresentable {
    let blocks: [String]

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let webView = context.coordinator.makeWebView()
        context.coordinator.pendingBlocks = blocks
        context.coordinator.loadInitialHTML()
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.update(blocks: blocks)
    }

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        coordinator.teardown()
    }

    @MainActor
    final class Coordinator: WebPreviewCoordinator {
        var pendingBlocks: [String] = []

        func loadInitialHTML() {
            let nonce = UUID().uuidString
            let html = BundledWebAssets.renderTemplate(named: "latex-snippet.html", replacements: [
                "CSP": WebPreviewCoordinator.contentSecurityPolicyMeta(nonce: nonce),
                "NONCE": nonce,
                "KATEX_CSS": BundledWebAssets.katexCSSURL,
                "KATEX_JS": BundledWebAssets.katexJSURL
            ])
            load(html: html, baseURL: BundledWebAssets.resourcesURL)
        }

        override func didLoad() {
            renderNow(blocks: pendingBlocks)
        }

        func update(blocks: [String]) {
            guard blocks != pendingBlocks else { return }
            pendingBlocks = blocks
            guard isLoaded else { return }
            renderNow(blocks: blocks)
        }

        private func renderNow(blocks: [String]) {
            guard let webView,
                  let data = try? JSONEncoder().encode(blocks),
                  let json = String(data: data, encoding: .utf8) else { return }
            webView.evaluateJavaScript("window.renderBlocks(\(json));", completionHandler: nil)
        }
    }
}
