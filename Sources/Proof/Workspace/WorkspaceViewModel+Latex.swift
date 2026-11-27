import AppKit
import Foundation
import PDFKit
import ProofCore

extension WorkspaceViewModel {
    // MARK: - Problems

    public var diagnostics: [TexDiagnostic] { compileResult?.diagnostics ?? [] }

    private func isLayoutWarning(_ d: TexDiagnostic) -> Bool {
        d.isWarning && (d.message.hasPrefix("Overfull") || d.message.hasPrefix("Underfull"))
    }

    /// Errors first, then warnings, honoring the inspector filters.
    internal func refreshProblems() {
        let list = diagnostics.filter { d in
            if !d.isWarning { return true }
            guard showWarnings else { return false }
            return showLayoutWarnings || !isLayoutWarning(d)
        }
        let errors = list.filter { !$0.isWarning }
        visibleDiagnostics = errors + list.filter { $0.isWarning }
        errorCount = errors.count
    }

    public var problemCount: Int { visibleDiagnostics.count }

    public func toggleProblems() {
        guard mode == .latex else { return }
        isProblemsVisible.toggle()
    }

    public func nextProblem() { stepProblem(by: 1) }
    public func previousProblem() { stepProblem(by: -1) }

    private func stepProblem(by delta: Int) {
        let list = visibleDiagnostics
        guard !list.isEmpty else { return }
        let idx = list.firstIndex { $0.id == selectedProblemID }
        let next = idx.map { ($0 + delta + list.count) % list.count } ?? (delta > 0 ? 0 : list.count - 1)
        jumpToProblem(list[next])
    }

    public func jumpToProblem(_ diag: TexDiagnostic) {
        selectedProblemID = diag.id
        guard let target = diag.file.isEmpty ? rootTexPath : diag.file else { return }
        openFile(target, revealLine: max(1, diag.line))
    }

    public func jumpToLogLine(_ line: BuildLogLine) {
        guard let file = line.file, let number = line.line else { return }
        let target: String
        if FileManager.default.fileExists(atPath: file) {
            target = file
        } else {
            let suffix = file.split(separator: "/").suffix(2).joined(separator: "/")
            target = flatFiles.first { $0.hasSuffix("/" + suffix) } ?? file
        }
        openFile(target, revealLine: max(1, number))
    }

    // MARK: - LaTeX Compilation & SyncTeX

    private var texPathOverride: String? {
        let p = (UserDefaults.standard.string(forKey: AppSettings.texPath) ?? "").trimmingCharacters(in: .whitespaces)
        return p.isEmpty ? nil : p
    }

    private var engineOverride: String? {
        let e = UserDefaults.standard.string(forKey: AppSettings.texEngine) ?? "auto"
        return e == "auto" || e.isEmpty ? nil : e
    }

    private var standardizedFolder: String {
        URL(fileURLWithPath: folder).standardizedFileURL.path
    }

    /// The user's explicit main document for this project, if it still exists.
    public var preferredMainFile: String? {
        let map = UserDefaults.standard.dictionary(forKey: AppSettings.mainFiles) as? [String: String] ?? [:]
        guard let path = map[standardizedFolder], FileManager.default.fileExists(atPath: path) else { return nil }
        return path
    }

    /// Chooses the document that Compile builds, independent of which chapter is open.
    public func setAsMainFile(_ path: String) {
        guard mode == .latex else { return }
        let standardized = URL(fileURLWithPath: path).standardizedFileURL.path
        guard FileManager.default.fileExists(atPath: standardized) else { return }
        let info = TexService.resolveRootAndEngine(file: standardized, workspaceRoot: folder)
        guard info.root == standardized else {
            showToast("\((standardized as NSString).lastPathComponent) has no \\documentclass, so it can't be the main file.", isError: true)
            return
        }
        var map = UserDefaults.standard.dictionary(forKey: AppSettings.mainFiles) as? [String: String] ?? [:]
        map[standardizedFolder] = standardized
        UserDefaults.standard.set(map, forKey: AppSettings.mainFiles)
        rootTexPath = nil
        resolveLatexContext(for: currentFile ?? standardized)
        showToast("Main file: \((standardized as NSString).lastPathComponent)")
    }

    public func revealMainFile() {
        guard let root = rootTexPath else { return }
        openFile(root)
    }

    internal func updatePreferredMainFile(from oldPath: String, to newPath: String) {
        var map = UserDefaults.standard.dictionary(forKey: AppSettings.mainFiles) as? [String: String] ?? [:]
        let standardizedOld = URL(fileURLWithPath: oldPath).standardizedFileURL.path
        guard map[standardizedFolder] == standardizedOld else { return }
        map[standardizedFolder] = URL(fileURLWithPath: newPath).standardizedFileURL.path
        UserDefaults.standard.set(map, forKey: AppSettings.mainFiles)
    }

    internal func removePreferredMainFile(_ path: String) {
        var map = UserDefaults.standard.dictionary(forKey: AppSettings.mainFiles) as? [String: String] ?? [:]
        let standardized = URL(fileURLWithPath: path).standardizedFileURL.path
        guard map[standardizedFolder] == standardized else { return }
        map.removeValue(forKey: standardizedFolder)
        UserDefaults.standard.set(map, forKey: AppSettings.mainFiles)
    }

    /// Single source of truth for resolving root `.tex` + engine, honoring the user's explicit
    /// `preferredMainFile` choice across both preview resolution and compilation.
    internal func resolvedRootAndEngine(for path: String) -> (root: String?, engine: String) {
        if let preferred = preferredMainFile {
            let preferredInfo = TexService.resolveRootAndEngine(file: preferred, workspaceRoot: folder)
            if preferredInfo.root == preferred {
                return preferredInfo
            }
        }
        return TexService.resolveRootAndEngine(file: path, workspaceRoot: folder)
    }

    internal func resolveLatexContext(for path: String) {
        let info = resolvedRootAndEngine(for: path)
        if let root = info.root {
            isSnippetMode = false
            texEngine = info.engine
            if rootTexPath != root {
                rootTexPath = root
                compileResult = nil
                buildLogLines = []
                let existingPdf = TexService.pdfPath(forRoot: root)
                if FileManager.default.fileExists(atPath: existingPdf),
                   let doc = PDFDocument(url: URL(fileURLWithPath: existingPdf)) {
                    activePdfPath = existingPdf
                    pdfDocument = doc
                    pdfPage = 1
                    pdfPageCount = doc.pageCount
                } else {
                    activePdfPath = nil
                    pdfDocument = nil
                    pdfPage = 1
                    pdfPageCount = 0
                }
            }
        } else {
            let ext = (path as NSString).pathExtension.lowercased()
            if ext == "tex" || ext == "ltx" {
                isSnippetMode = true
                rootTexPath = nil
                activePdfPath = nil
                pdfDocument = nil
                pdfPage = 1
                pdfPageCount = 0
                compileResult = nil
                buildLogLines = []
            }
        }
    }

    public func compileOrStop() {
        guard mode == .latex else { return }
        if isCompiling {
            stopCompile()
            return
        }
        guard currentFile != nil else {
            showToast("Open a .tex file first")
            return
        }
        guard appState.texFound || texPathOverride != nil else {
            offerTeXSetup()
            return
        }
        guard writeToDisk() else { return }
        startCompile(announceMissingRoot: true)
    }

    private func offerTeXSetup() {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "LaTeX isn't installed"
        alert.informativeText = "Proof needs MacTeX to build PDFs. You can keep writing, and the math preview still works without it."
        alert.addButton(withTitle: "Get MacTeX")
        alert.addButton(withTitle: "Not Now")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "https://www.tug.org/mactex/") {
            NSWorkspace.shared.open(url)
        }
    }

    public func stopCompile() {
        guard isCompiling else { return }
        texRunner.cancelCompile()
        isCompiling = false
    }

    /// Starts a build of the current file's root (honoring `preferredMainFile`); restarts any running build.
    internal func startCompile(announceMissingRoot: Bool) {
        guard mode == .latex, let file = currentFile else { return }
        let info = resolvedRootAndEngine(for: file)
        guard let root = info.root else {
            isSnippetMode = true
            if announceMissingRoot {
                showToast("No \\documentclass: previewing math snippets live. Add \\documentclass to compile.")
            }
            return
        }
        guard appState.texFound || texPathOverride != nil else {
            if announceMissingRoot {
                showToast("LaTeX isn't installed. Install MacTeX to build PDFs.", isError: true)
            }
            return
        }

        isSnippetMode = false
        rootTexPath = root
        texEngine = info.engine

        let runID = texRunner.reserveRunID()
        latestRunID = runID
        isCompiling = true
        let manual = announceMissingRoot

        let runner = texRunner
        let engine = engineOverride
        let texbin = texPathOverride
        let folder = folder
        Task { [weak self] in
            let (outcome, logLines, pdf) = await Task.detached(priority: .userInitiated) {
                let outcome = Result { try runner.compile(root: root, engine: engine, texbinOverride: texbin, runID: runID) }
                let usable = (try? outcome.get()).flatMap { $0.cancelled || $0.superseded ? nil : $0 }
                let logLines = usable.map { BuildLog.parse($0.log, root: folder) } ?? []
                let pdf = UncheckedBox(value: usable?.pdfPath.flatMap { PDFDocument(url: URL(fileURLWithPath: $0)) })
                return (outcome, logLines, pdf)
            }.value
            self?.finishCompile(outcome, logLines: logLines, pdf: pdf.value, root: root, runID: runID, manual: manual)
        }
    }

    private func finishCompile(
        _ outcome: Result<CompileResult, Error>,
        logLines: [BuildLogLine],
        pdf: PDFDocument?,
        root: String,
        runID: Int,
        manual: Bool
    ) {
        guard runID == latestRunID else { return }
        isCompiling = false
        guard rootTexPath == root else { return }
        switch outcome {
        case .failure(let err):
            compileResult = nil
            buildLogLines = [BuildLogLine(id: 0, text: err.localizedDescription, severity: .error)]
            showToast("Compile failed: \(err.localizedDescription)", isError: true)
        case .success(let res):
            if res.cancelled || res.superseded || !texRunner.isCurrentRun(res.runID) { return }
            compileResult = res
            buildLogLines = logLines
            texEngine = res.engine
            if let pdfPath = res.pdfPath, let doc = pdf {
                activePdfPath = pdfPath
                pdfDocument = doc
                pdfPage = 1
                pdfPageCount = doc.pageCount
            }
            if res.timedOut {
                showToast("Compilation took longer than 5 minutes and was stopped. See the Log.")
            } else if res.ok {
                showToast(String(format: "Compiled in %.1f s", Double(res.elapsedMs) / 1000.0))
            }
            if !res.ok {
                selectedProblemID = nil
                problemsTab = diagnostics.isEmpty ? .log : .problems
                isProblemsVisible = true
                if let first = visibleDiagnostics.first(where: { !$0.isWarning }) {
                    if manual { jumpToProblem(first) } else { selectedProblemID = first.id }
                }
            }
        }
    }

    public func syncForward() {
        guard mode == .latex else { return }
        guard let file = currentFile, let pdf = activePdfPath, pdfDocument != nil else {
            showToast("Compile first to generate a PDF")
            return
        }
        let line = cursorLine
        let col = cursorCol
        let texbin = texPathOverride
        Task { [weak self] in
            let spots = await Task.detached(priority: .userInitiated) {
                TexProcessRunner.synctexView(file: file, line: line, col: col, pdf: pdf, texbinOverride: texbin)
            }.value
            guard let self else { return }
            if spots.isEmpty {
                self.showToast("No matching SyncTeX position in PDF")
            } else {
                self.syncTexSpots = spots
                self.syncTexTrigger = UUID()
            }
        }
    }

    public func syncInverseFromPdf(page: Int, x: Double, y: Double) {
        guard let pdf = activePdfPath else { return }
        let texbin = texPathOverride
        Task { [weak self] in
            let loc = await Task.detached(priority: .userInitiated) {
                TexProcessRunner.synctexEdit(pdf: pdf, page: page, x: x, y: y, texbinOverride: texbin)
            }.value
            guard let self else { return }
            if let loc {
                self.openFile(loc.file, revealLine: loc.line)
            } else {
                self.showToast("No source line found for that PDF location")
            }
        }
    }

    public func cleanBuild() {
        guard mode == .latex else { return }
        isCleanConfirmVisible = true
    }

    public func performCleanBuild() {
        guard let root = rootTexPath else {
            showToast("Nothing to clean: no root document")
            return
        }
        do {
            try TexProcessRunner.cleanBuild(root: root)
            activePdfPath = nil
            pdfDocument = nil
            pdfPage = 1
            pdfPageCount = 0
            compileResult = nil
            buildLogLines = []
            showToast("Build files removed")
        } catch {
            showToast("Couldn't remove build files: \(error.localizedDescription)", isError: true)
        }
    }
}

/// Hands a freshly built `PDFDocument` from the compile task to the main actor. Nothing else
/// touches it in between, so the missing `Sendable` conformance is not a real data race.
private struct UncheckedBox<T>: @unchecked Sendable {
    let value: T
}
