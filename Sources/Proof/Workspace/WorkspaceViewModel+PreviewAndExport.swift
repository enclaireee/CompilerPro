import AppKit
import Foundation
import ProofCore
import UniformTypeIdentifiers

extension WorkspaceViewModel {
    // MARK: - Layout & Zoom

    public func setLayout(_ newLayout: EditorLayout) {
        layout = newLayout
    }

    public func zoom(_ command: PDFZoomCommand) {
        switch mode {
        case .latex:
            pdfZoomCommand = (UUID(), command)
        case .mermaid:
            switch command {
            case .zoomIn: mermaidZoom = min(6.0, mermaidZoom * 1.25)
            case .zoomOut: mermaidZoom = max(0.2, mermaidZoom * 0.8)
            case .set(let s): mermaidZoom = min(6.0, max(0.2, Double(s)))
            case .fitWidth, .fitPage, .actualSize:
                mermaidZoom = 1.0
                mermaidPan = .zero
            }
        case .markdown:
            break
        }
    }

    /// Called by the PDF view whenever its scale changes (possibly during a view update, so deferred).
    public func pdfZoomChanged(_ scale: CGFloat, _ mode: PDFZoomMode) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.pdfZoomMode = mode
            if self.pdfScale != scale { self.pdfScale = scale }
        }
    }

    public var zoomScale: CGFloat {
        mode == .mermaid ? CGFloat(mermaidZoom) : pdfScale
    }

    // MARK: - PDF Find, Page Navigation & Printing

    public var canPrintPDF: Bool { mode == .latex && !isSnippetMode && pdfDocument != nil }

    public func printPDF() {
        guard canPrintPDF else { return }
        pdfActionRequest = (UUID(), .print)
    }

    public func togglePDFSearch() {
        isPDFSearchVisible.toggle()
        if isPDFSearchVisible {
            let query = pdfSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            if !query.isEmpty {
                pdfActionRequest = (UUID(), .find(query, forward: true))
            }
        } else {
            pdfFindCurrent = 0
            pdfFindTotal = nil
            pdfActionRequest = (UUID(), .clearFind)
        }
    }

    public func findInPDF(forward: Bool = true) {
        let query = pdfSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            if !isPDFSearchVisible { isPDFSearchVisible = true }
            return
        }
        if !isPDFSearchVisible { isPDFSearchVisible = true }
        pdfActionRequest = (UUID(), .find(query, forward: forward))
    }

    public func resetPDFFindProgress() {
        if pdfFindCurrent != 0 { pdfFindCurrent = 0 }
        if pdfFindTotal != nil { pdfFindTotal = nil }
    }

    public func goToPDFPage(_ page: Int) {
        guard pdfPageCount > 0 else { return }
        pdfActionRequest = (UUID(), .goToPage(min(max(1, page), pdfPageCount)))
    }

    public func pdfPageChanged(_ page: Int, count: Int) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            if self.pdfPageCount != count { self.pdfPageCount = count }
            if self.pdfPage != page { self.pdfPage = page }
        }
    }

    public func pdfFindProgressChanged(current: Int?, total: Int?) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let currentValue = current ?? 0
            if self.pdfFindCurrent != currentValue { self.pdfFindCurrent = currentValue }
            if self.pdfFindTotal != total { self.pdfFindTotal = total }
        }
    }

    // MARK: - Export

    public func export() {
        switch mode {
        case .latex: exportPdf()
        case .mermaid: exportMermaid(format: "svg")
        case .markdown: exportMarkdownPDF()
        }
    }

    public func exportMarkdownPDF() {
        guard currentFile != nil else {
            showToast("Open a Markdown file first")
            return
        }
        flushText()
        let stem = currentFile.map { (($0 as NSString).lastPathComponent as NSString).deletingPathExtension } ?? "document"
        let panel = NSSavePanel()
        panel.title = "Export PDF"
        panel.nameFieldStringValue = "\(stem).pdf"
        panel.allowedContentTypes = [.pdf]
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        markdownExportRequest = (UUID(), dest.path)
    }

    public func exportPdf() {
        guard let pdf = activePdfPath, FileManager.default.fileExists(atPath: pdf) else {
            showToast("Compile first to generate a PDF")
            return
        }
        let panel = NSSavePanel()
        panel.title = "Export PDF"
        panel.nameFieldStringValue = (pdf as NSString).lastPathComponent
        panel.allowedContentTypes = [.pdf]
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        do {
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.copyItem(at: URL(fileURLWithPath: pdf), to: dest)
            showToast("Exported \(dest.lastPathComponent)")
        } catch {
            showToast("Export failed: \(error.localizedDescription)", isError: true)
        }
    }

    public func exportMermaid(format: String) {
        let stem: String
        if let f = currentFile {
            stem = ((f as NSString).lastPathComponent as NSString).deletingPathExtension
        } else {
            stem = "diagram"
        }
        let panel = NSSavePanel()
        panel.title = "Export Mermaid \(format.uppercased())"
        panel.nameFieldStringValue = "\(stem).\(format)"
        panel.allowedContentTypes = [format].compactMap { UTType(filenameExtension: $0) }
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        mermaidExportRequest = (UUID(), format, dest.path, mermaidWhiteExport)
    }
}
