import AppKit
import ProofCore
import SwiftUI
import WebKit

public struct MarkdownPreviewView: View {
    public let fileKey: String?
    public let markdownText: String
    public let baseDirectory: String
    public let topLine: Int
    public let workspaceRoot: String?
    public let allowedExtensions: [String]
    public let onOpenRelativeMarkdown: (String) -> Void
    public let exportRequest: (id: UUID, destPath: String)?
    public let onExportCompleted: (String, Bool) -> Void
    public let onToggleTask: (Int, Bool) -> Void

    public init(
        fileKey: String? = nil,
        markdownText: String,
        baseDirectory: String,
        topLine: Int,
        workspaceRoot: String? = nil,
        allowedExtensions: [String] = WorkspaceMode.markdown.extensions,
        exportRequest: (id: UUID, destPath: String)? = nil,
        onExportCompleted: @escaping (String, Bool) -> Void = { _, _ in },
        onToggleTask: @escaping (Int, Bool) -> Void = { _, _ in },
        onOpenRelativeMarkdown: @escaping (String) -> Void
    ) {
        self.fileKey = fileKey
        self.markdownText = markdownText
        self.baseDirectory = baseDirectory
        self.topLine = topLine
        self.workspaceRoot = workspaceRoot
        self.allowedExtensions = allowedExtensions
        self.exportRequest = exportRequest
        self.onExportCompleted = onExportCompleted
        self.onToggleTask = onToggleTask
        self.onOpenRelativeMarkdown = onOpenRelativeMarkdown
    }

    public var body: some View {
        MarkdownWebCanvas(
            fileKey: fileKey,
            markdownText: markdownText,
            baseDirectory: baseDirectory,
            topLine: topLine,
            workspaceRoot: workspaceRoot ?? baseDirectory,
            allowedExtensions: allowedExtensions,
            exportRequest: exportRequest,
            onExportCompleted: onExportCompleted,
            onToggleTask: onToggleTask,
            onOpenRelativeMarkdown: onOpenRelativeMarkdown
        )
    }
}

private struct MarkdownWebCanvas: NSViewRepresentable {
    let fileKey: String?
    let markdownText: String
    let baseDirectory: String
    let topLine: Int
    let workspaceRoot: String
    let allowedExtensions: [String]
    let exportRequest: (id: UUID, destPath: String)?
    let onExportCompleted: (String, Bool) -> Void
    let onToggleTask: (Int, Bool) -> Void
    let onOpenRelativeMarkdown: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        let webView = context.coordinator.makeWebView(messageHandlerName: "mdBridge", allowEval: true)
        context.coordinator.lastExportID = exportRequest?.id
        context.coordinator.loadPage()
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.update()
        if let req = exportRequest, req.id != context.coordinator.lastExportID {
            context.coordinator.lastExportID = req.id
            context.coordinator.performExport(req)
        }
    }

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        coordinator.teardown()
    }

    @MainActor
    final class Coordinator: WebPreviewCoordinator, WKScriptMessageHandler {
        var parent: MarkdownWebCanvas
        private var loadedBaseDirectory: String?
        private var loadedFileKey: String?
        private var lastMarkdown = ""
        private var lastTopLine = 1
        private var debounceWork: DispatchWorkItem?
        var lastExportID: UUID?
        private var queuedExport: (id: UUID, destPath: String)?

        init(_ parent: MarkdownWebCanvas) {
            self.parent = parent
        }

        func loadPage() {
            debounceWork?.cancel()
            loadedBaseDirectory = parent.baseDirectory
            loadedFileKey = parent.fileKey
            let nonce = UUID().uuidString
            let html = BundledWebAssets.renderTemplate(named: "markdown-host.html", replacements: [
                "CSP": WebPreviewCoordinator.contentSecurityPolicyMeta(nonce: nonce, allowEval: true),
                "NONCE": nonce,
                "KATEX_CSS": BundledWebAssets.katexCSSURL,
                "MARKDOWN_IT_JS": BundledWebAssets.markdownItURL,
                "KATEX_JS": BundledWebAssets.katexJSURL,
                "MERMAID_JS": BundledWebAssets.mermaidURL
            ])
            load(html: html, baseURL: URL(fileURLWithPath: parent.baseDirectory, isDirectory: true))
        }

        override func didLoad() {
            lastMarkdown = parent.markdownText
            lastTopLine = parent.topLine
            renderNow(markdown: lastMarkdown, resetScroll: true)
            scrollToLineNow(lastTopLine)
            if let queuedExport {
                self.queuedExport = nil
                performExport(queuedExport)
            }
        }

        func performExport(_ request: (id: UUID, destPath: String)) {
            guard isLoaded, let webView else {
                queuedExport = request
                return
            }
            debounceWork?.cancel()
            lastMarkdown = parent.markdownText
            // Await Mermaid hydration and switch diagrams to light theme before printing to PDF.
            webView.callAsyncJavaScript(
                "return await window.prepareForPDFExport(md);",
                arguments: ["md": lastMarkdown],
                in: nil,
                in: .page
            ) { [weak self] _ in
                self?.createPDF(for: request, from: webView)
            }
        }

        private func createPDF(for request: (id: UUID, destPath: String), from webView: WKWebView) {
            webView.createPDF(configuration: WKPDFConfiguration()) { [weak self] result in
                webView.evaluateJavaScript("window.restoreAfterPDFExport();", completionHandler: nil)
                guard let self else { return }
                switch result {
                case .failure(let error):
                    self.parent.onExportCompleted("Export failed: \(error.localizedDescription)", true)
                case .success(let data):
                    do {
                        try FileService.atomicWrite(path: request.destPath, data: data)
                        self.parent.onExportCompleted("Exported \((request.destPath as NSString).lastPathComponent)", false)
                    } catch {
                        self.parent.onExportCompleted("Export failed: \(error.localizedDescription)", true)
                    }
                }
            }
        }

        func update() {
            if parent.baseDirectory != loadedBaseDirectory {
                loadPage()
                return
            }
            guard isLoaded else { return }

            let fileChanged = parent.fileKey != loadedFileKey
            if fileChanged {
                loadedFileKey = parent.fileKey
                lastMarkdown = parent.markdownText
                lastTopLine = parent.topLine
                debounceWork?.cancel()
                renderNow(markdown: lastMarkdown, resetScroll: true)
                return
            }

            if parent.markdownText != lastMarkdown {
                lastMarkdown = parent.markdownText
                debounceWork?.cancel()
                let work = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    self.renderNow(markdown: self.lastMarkdown, resetScroll: false)
                }
                debounceWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
            }
            if parent.topLine != lastTopLine {
                lastTopLine = parent.topLine
                scrollToLineNow(lastTopLine)
            }
        }

        private func renderNow(markdown: String, resetScroll: Bool) {
            guard let webView,
                  let data = try? JSONEncoder().encode(markdown),
                  let json = String(data: data, encoding: .utf8) else { return }
            webView.evaluateJavaScript("window.renderMarkdown(\(json), \(resetScroll ? "true" : "false"));", completionHandler: nil)
        }

        private func scrollToLineNow(_ line: Int) {
            webView?.evaluateJavaScript("window.syncScrollToLine(\(line));", completionHandler: nil)
        }

        private func follow(link: String) {
            if let url = LinkPolicy.externalURL(link) {
                NSWorkspace.shared.open(url)
            } else if let path = LinkPolicy.resolveWorkspaceFile(
                href: link,
                baseDirectory: parent.baseDirectory,
                workspaceRoot: parent.workspaceRoot,
                allowedExtensions: parent.allowedExtensions
            ) {
                parent.onOpenRelativeMarkdown(path)
            }
        }

        override func linkActivated(_ url: URL) {
            follow(link: url.absoluteString)
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let dict = message.body as? [String: Any] else { return }
            if let rel = dict["openRelative"] as? String {
                follow(link: rel)
            } else if let ext = dict["openExternal"] as? String, let url = LinkPolicy.externalURL(ext) {
                NSWorkspace.shared.open(url)
            } else if let line = dict["toggleTask"] as? Int, let checked = dict["checked"] as? Bool {
                parent.onToggleTask(line, checked)
            }
        }
    }
}
