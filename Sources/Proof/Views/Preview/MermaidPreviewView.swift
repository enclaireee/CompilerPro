import ProofCore
import SwiftUI
import WebKit

public struct MermaidPreviewView: View {
    @Bindable var viewModel: WorkspaceViewModel

    public init(viewModel: WorkspaceViewModel) {
        self.viewModel = viewModel
    }

    private var isEmpty: Bool {
        viewModel.editorText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var body: some View {
        ZStack(alignment: .bottom) {
            if isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "point.3.connected.trianglepath.dotted")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text("Type a Mermaid diagram on the left to preview it live.")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .underPageBackgroundColor))
            } else {
                MermaidWebCanvas(
                    code: viewModel.editorText,
                    zoom: $viewModel.mermaidZoom,
                    pan: $viewModel.mermaidPan,
                    errorMessage: $viewModel.mermaidError,
                    exportRequest: viewModel.mermaidExportRequest,
                    onExportCompleted: { msg, isErr in
                        viewModel.showToast(msg, isError: isErr)
                    }
                )
            }

            if let err = viewModel.mermaidError {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                    Text(err)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.red)
                        .lineLimit(5)
                        .textSelection(.enabled)
                    Spacer()
                }
                .padding(12)
                .background(.ultraThinMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.red.opacity(0.4), lineWidth: 1)
                )
                .padding(14)
            }
        }
        .onChange(of: viewModel.mermaidExportRequest?.id) { _, newID in
            guard newID != nil, isEmpty else { return }
            viewModel.showToast("Export failed: the diagram is empty", isError: true)
        }
    }
}

struct MermaidWebCanvas: NSViewRepresentable {
    typealias ExportRequest = (id: UUID, format: String, destPath: String, whiteBg: Bool)

    let code: String
    @Binding var zoom: Double
    @Binding var pan: CGSize
    @Binding var errorMessage: String?
    let exportRequest: ExportRequest?
    let onExportCompleted: (String, Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        let coordinator = context.coordinator
        let webView = coordinator.makeWebView(messageHandlerName: "mermaidBridge", allowEval: true)
        coordinator.lastExportID = exportRequest?.id
        coordinator.loadInitialHTML()
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        coordinator.syncViewAndCode()
        if let req = exportRequest, req.id != coordinator.lastExportID {
            coordinator.lastExportID = req.id
            coordinator.performExport(req)
        }
    }

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        coordinator.teardown()
    }

    @MainActor
    final class Coordinator: WebPreviewCoordinator, WKScriptMessageHandler {
        var parent: MermaidWebCanvas
        var lastExportID: UUID?
        private var lastCode = ""
        private var lastZoom = 1.0
        private var lastPan = CGSize.zero
        private var queuedExport: ExportRequest?
        private var debounceWork: DispatchWorkItem?

        init(_ parent: MermaidWebCanvas) {
            self.parent = parent
        }

        func loadInitialHTML() {
            let nonce = UUID().uuidString
            let html = BundledWebAssets.renderTemplate(named: "mermaid-host.html", replacements: [
                "CSP": WebPreviewCoordinator.contentSecurityPolicyMeta(nonce: nonce, allowEval: true),
                "NONCE": nonce,
                "MERMAID_JS": BundledWebAssets.mermaidURL
            ])
            load(html: html, baseURL: BundledWebAssets.resourcesURL)
        }

        override func didLoad() {
            lastZoom = parent.zoom
            lastPan = parent.pan
            webView?.evaluateJavaScript("window.setView(\(lastZoom), \(lastPan.width), \(lastPan.height));", completionHandler: nil)
            lastCode = parent.code
            renderNow(code: lastCode)
            if let req = queuedExport {
                queuedExport = nil
                performExport(req)
            }
        }

        func syncViewAndCode() {
            guard isLoaded else { return }
            if parent.pan != lastPan {
                lastPan = parent.pan
                lastZoom = parent.zoom
                webView?.evaluateJavaScript("window.setView(\(lastZoom), \(lastPan.width), \(lastPan.height));", completionHandler: nil)
            } else if abs(parent.zoom - lastZoom) > 0.0001 {
                lastZoom = parent.zoom
                webView?.evaluateJavaScript("window.zoomTo(\(lastZoom));", completionHandler: nil)
            }
            guard parent.code != lastCode else { return }
            lastCode = parent.code
            debounceWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.debounceWork = nil
                self.renderNow(code: self.lastCode)
            }
            debounceWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
        }

        private func renderNow(code: String) {
            guard let webView else { return }
            let encoded = (try? JSONEncoder().encode(code)).flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
            webView.evaluateJavaScript("window.renderDiagram(\(encoded));", completionHandler: nil)
        }

        func performExport(_ req: ExportRequest) {
            guard isLoaded, let webView else {
                queuedExport = req
                return
            }
            if let pending = debounceWork {
                pending.cancel()
                debounceWork = nil
                renderNow(code: lastCode)
            }
            let call = req.format == "svg" ? "return await window.exportSVG(whiteBg);" : "return await window.exportPNGBase64(whiteBg);"
            webView.callAsyncJavaScript(call, arguments: ["whiteBg": req.whiteBg], in: nil, in: .page) { [weak self] result in
                guard let self else { return }
                guard case .success(let value) = result, let payload = value as? String, !payload.isEmpty else {
                    self.parent.onExportCompleted("Export failed: no rendered diagram", true)
                    return
                }
                do {
                    if req.format == "svg" {
                        try FileService.atomicWriteText(path: req.destPath, contents: payload)
                    } else {
                        guard let data = Data(base64Encoded: payload) else {
                            self.parent.onExportCompleted("PNG export failed", true)
                            return
                        }
                        try FileService.atomicWrite(path: req.destPath, data: data)
                    }
                    self.parent.onExportCompleted("Exported \((req.destPath as NSString).lastPathComponent)", false)
                } catch {
                    self.parent.onExportCompleted("Export failed: \(error.localizedDescription)", true)
                }
            }
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let dict = message.body as? [String: Any] else { return }
            if let err = dict["error"] as? String {
                parent.errorMessage = err.isEmpty ? nil : err
            }
            if let z = dict["zoom"] as? Double, let x = dict["panX"] as? Double, let y = dict["panY"] as? Double,
               z.isFinite, x.isFinite, y.isFinite {
                lastZoom = min(6, max(0.2, z))
                lastPan = CGSize(width: x, height: y)
                if parent.zoom != lastZoom { parent.zoom = lastZoom }
                if parent.pan != lastPan { parent.pan = lastPan }
            }
        }
    }
}
