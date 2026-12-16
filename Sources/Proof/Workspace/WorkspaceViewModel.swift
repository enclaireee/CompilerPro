import AppKit
import Foundation
import Observation
import PDFKit
import ProofCore
import SwiftUI

public enum EditorLayout: String, CaseIterable {
    case editor, split, preview

    var title: String {
        switch self {
        case .editor: return "Editor"
        case .split: return "Split"
        case .preview: return "Preview"
        }
    }

    var symbolName: String {
        switch self {
        case .editor: return "rectangle.lefthalf.filled"
        case .split: return "rectangle.split.2x1"
        case .preview: return "rectangle.righthalf.filled"
        }
    }
}

@MainActor
@Observable
public final class WorkspaceViewModel {
    public let windowID = UUID()
    public let initialRef: ProjectRef
    public var mode: WorkspaceMode
    public var folder: String
    public var isScratchpad: Bool
    public var isFolderWorkspace: Bool
    @ObservationIgnored public unowned let appState: AppState

    // Scratchpad per-mode buffers so switching LaTeX / Mermaid / Markdown never loses drafts.
    @ObservationIgnored internal var scratchBuffers: [WorkspaceMode: String] = [:]
    @ObservationIgnored internal var scratchEditedModes: Set<WorkspaceMode> = []
    @ObservationIgnored internal var scratchBuildDir: URL?

    public var hasActiveDocument: Bool { isScratchpad || currentFile != nil }

    public var editorFileKey: String? {
        if isScratchpad {
            return "scratch://\(windowID.uuidString)/\(mode.rawValue)"
        }
        return currentFile
    }

    // Window feedback
    public var statusMessage: String?
    public var alert: AppAlert?
    @ObservationIgnored private var statusTask: Task<Void, Never>?

    // Sidebar & Tree
    public var treeEntries: [FileEntry] = []
    public var flatFiles: [String] = []
    @ObservationIgnored internal var directoryPaths: Set<String> = []
    public var outlineHeadings: [OutlineHeading] = []
    public var activeOutlineLine: Int?

    // Editor State
    public var currentFile: String?
    /// True until the first tree scan has picked (or failed to pick) a file to open.
    public internal(set) var isOpeningProject = true
    public var editorText: String = ""
    @ObservationIgnored public internal(set) var savedText: String = ""
    public internal(set) var isDirty = false
    public internal(set) var wordCount = 0
    public internal(set) var textFormat: TextFormat = .default
    public var cursorLine = 1
    public var cursorCol = 1
    public var topVisibleLine = 1
    public var revealRequest: (id: UUID, line: Int)?
    public var cursorRestoreRequest: (id: UUID, line: Int, col: Int)?
    public var formatRequest: (id: UUID, kind: FormatKind)?
    public var editRequest: (id: UUID, range: NSRange, replacement: String)?
    public var layout: EditorLayout = .split
    public var isSidebarVisible: Bool = false

    /// A file that changed on disk while the buffer had unsaved edits.
    public struct ExternalChange: Identifiable {
        public let id = UUID()
        public let path: String
        public let text: String
        public let format: TextFormat
        /// Identifies this version of the disk contents, so "Keep My Changes" is not re-asked.
        let signature: String
    }
    public var externalChange: ExternalChange?
    @ObservationIgnored internal var dismissedExternalSignature: String?

    public enum FormatKind {
        case bold
        case italic
        case toggleComment
    }

    // Quick Open (⌘P)
    public var isQuickOpenVisible: Bool = false
    public var quickOpenQuery: String = ""
    public var quickOpenSelection: Int = 0

    // File-operation prompts (presented by WorkspaceView)
    public struct NamePrompt: Identifiable {
        public enum Kind { case newFile(directory: String), newFolder(directory: String), rename(path: String, isDirectory: Bool) }
        public let id = UUID()
        public let kind: Kind
    }
    public var namePrompt: NamePrompt?
    public var promptText: String = ""
    public var isGoToLineVisible: Bool = false
    public var goToLineText: String = ""
    public var trashTarget: String?
    public var isCleanConfirmVisible: Bool = false

    // LaTeX Mode State
    public var rootTexPath: String?
    public var texEngine: String = "pdflatex"
    public var isSnippetMode: Bool = false
    public var isCompiling: Bool = false
    public var compileResult: CompileResult? { didSet { refreshProblems() } }
    public internal(set) var buildLogLines: [BuildLogLine] = []
    public var activePdfPath: String?
    public var pdfDocument: PDFDocument?
    public var syncTexSpots: [SyncTexSpot] = []
    public var syncTexTrigger: UUID = UUID()
    public var pdfZoomCommand: (id: UUID, command: PDFZoomCommand)?
    public var pdfActionRequest: (id: UUID, action: PDFAction)?
    public var pdfScale: CGFloat = 1.0
    public var pdfPage: Int = 1
    public var pdfPageCount: Int = 0
    public var isPDFSearchVisible: Bool = false
    public var pdfSearchQuery: String = ""
    public internal(set) var pdfFindCurrent = 0
    public internal(set) var pdfFindTotal: Int?
    /// Last mode reported by the PDF view; nil until the first change (Settings default applies).
    @ObservationIgnored public var pdfZoomMode: PDFZoomMode?

    // Problems inspector
    public enum ProblemsTab: String, CaseIterable {
        case problems = "Problems"
        case log = "Log"
    }
    public var isProblemsVisible: Bool = false
    public var problemsTab: ProblemsTab = .problems
    public var showWarnings: Bool = true { didSet { refreshProblems() } }
    public var showLayoutWarnings: Bool = false { didSet { refreshProblems() } }
    public var selectedProblemID: String?
    public internal(set) var errorCount = 0
    public internal(set) var visibleDiagnostics: [TexDiagnostic] = []

    // Mermaid Mode State
    public var mermaidZoom: Double = 1.0
    public var mermaidPan: CGSize = .zero
    public var mermaidWhiteExport: Bool = false
    public var mermaidError: String?
    public var mermaidExportRequest: (id: UUID, format: String, destPath: String, whiteBg: Bool)?
    public var markdownExportRequest: (id: UUID, destPath: String)?

    // Internal coordination (not observed by SwiftUI)
    @ObservationIgnored internal let texRunner = TexProcessRunner()
    @ObservationIgnored internal var latestRunID = -1
    @ObservationIgnored internal var textFlushTask: Task<Void, Never>?
    @ObservationIgnored internal var recoveryTask: Task<Void, Never>?
    @ObservationIgnored internal var lastRecoveryWrite = Date.distantPast
    @ObservationIgnored internal var lastDiskStamp: DiskStamp?
    @ObservationIgnored internal var diskCheckTask: Task<Void, Never>?
    @ObservationIgnored internal var quickOpenCache: (query: String, files: [String], hits: [String])?
    @ObservationIgnored internal var pendingText: String?
    @ObservationIgnored internal var offeredRecoveryPaths = Set<String>()
    @ObservationIgnored internal var focusObserver: NSObjectProtocol?
    @ObservationIgnored internal var cursorCache: [String: (line: Int, col: Int)] = [:]
    @ObservationIgnored internal var treeTask: Task<Void, Never>?
    @ObservationIgnored internal var initialLoadTask: Task<Void, Never>?
    @ObservationIgnored internal var treeGeneration = 0
    @ObservationIgnored private var folderWatchSource: DispatchSourceFileSystemObject?
    @ObservationIgnored private var fileWatchSource: DispatchSourceFileSystemObject?
    @ObservationIgnored private var fileWatchDebounce: Task<Void, Never>?
    @ObservationIgnored private var folderWatchDebounce: Task<Void, Never>?

    internal struct DiskStamp: Equatable, Sendable {
        let path: String
        let modified: Date?
        let size: Int?
    }

    public var folderName: String {
        if isScratchpad { return "Scratchpad" }
        return (folder as NSString).lastPathComponent
    }

    public var currentFileName: String {
        if isScratchpad { return mode.defaultFileName }
        guard let currentFile else { return folderName }
        return (currentFile as NSString).lastPathComponent
    }

    /// Window title adapted to scratchpad, single-file, or folder workspace.
    public var windowTitle: String {
        if isScratchpad { return "Scratchpad" }
        if !isFolderWorkspace { return currentFileName }
        return folderName
    }

    /// Window subtitle adapted to workspace kind.
    public var windowSubtitle: String {
        if isScratchpad {
            return isDirty ? "Edited · \(mode.shortLabel)" : "\(mode.shortLabel) · Unsaved"
        }
        if !isFolderWorkspace {
            return (folder as NSString).abbreviatingWithTildeInPath
        }
        return currentRelativePath
    }

    /// Path of the current file relative to the project folder (window subtitle).
    public var currentRelativePath: String {
        guard let currentFile else { return "" }
        return relativePath(currentFile)
    }

    public func relativePath(_ path: String) -> String {
        guard !folder.isEmpty else { return (path as NSString).lastPathComponent }
        let prefix = folder.hasSuffix("/") ? folder : folder + "/"
        return path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : (path as NSString).lastPathComponent
    }

    // MARK: - Init / teardown

    public init(ref: ProjectRef, initialFile: String?, appState: AppState) {
        self.initialRef = ref
        self.mode = ref.mode
        self.folder = ref.folder
        self.isScratchpad = ref.isScratchpad
        self.isFolderWorkspace = ref.isFolder
        self.isSidebarVisible = ref.isFolder
        self.appState = appState

        if ref.isScratchpad {
            let starter = ref.mode.scratchpadStarter
            self.scratchBuffers[ref.mode] = starter
            self.editorText = starter
            self.savedText = starter
            self.isDirty = false
            self.isOpeningProject = false
            self.wordCount = Self.countWords(starter)
            self.updateOutlineImmediately()

            if ref.mode == .latex {
                self.prepareLatexScratchpadPreview()
            }
        } else {
            // Scan off the main actor so a huge folder opens its window at once; the file follows.
            treeGeneration += 1
            let generation = treeGeneration
            let root = ref.folder
            let extensions = ref.mode.browsableExtensions
            let targetFile = ref.singleFilePath ?? initialFile
            initialLoadTask = Task { [weak self] in
                if !ref.isFolder, let targetFile {
                    await MainActor.run { [weak self] in
                        guard let self, !Task.isCancelled else { return }
                        self.isOpeningProject = false
                        self.openFile(targetFile)
                        if self.mode == .latex, !self.isSnippetMode, self.rootTexPath != nil, self.pdfDocument == nil,
                           self.appState.texFound {
                            self.startCompile(announceMissingRoot: false)
                        }
                    }
                    // Also lazily populate sibling files so if user toggles sidebar, it's ready.
                    let scan = Task.detached(priority: .utility) {
                        FileService.listTree(root: root, extensions: extensions)
                    }
                    let entries = await withTaskCancellationHandler { await scan.value } onCancel: { scan.cancel() }
                    guard let self, !Task.isCancelled else { return }
                    let files = FileService.flattenFiles(entries)
                    if self.treeGeneration == generation {
                        self.applyTree(entries, flatFiles: files)
                    }
                    return
                }

                let scan = Task.detached(priority: .userInitiated) {
                    FileService.listTree(root: root, extensions: extensions)
                }
                let entries = await withTaskCancellationHandler { await scan.value } onCancel: { scan.cancel() }
                guard let self, !Task.isCancelled else { return }
                let files = FileService.flattenFiles(entries)
                if self.treeGeneration == generation {
                    self.applyTree(entries, flatFiles: files)
                }
                defer { self.isOpeningProject = false }
                guard self.currentFile == nil else { return }
                if let candidate = self.resolveInitialFile(requested: targetFile, files: files) {
                    self.openFile(candidate)
                }
                if self.mode == .latex, !self.isSnippetMode, self.rootTexPath != nil, self.pdfDocument == nil,
                   self.appState.texFound {
                    self.startCompile(announceMissingRoot: false)
                }
            }
            startWatchingFolder()
        }

        focusObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleWindowFocus()
            }
        }
    }

    public func switchScratchpadMode(to newMode: WorkspaceMode) {
        guard isScratchpad, newMode != mode else { return }
        flushText()
        scratchBuffers[mode] = editorText
        if isDirty { scratchEditedModes.insert(mode) }

        stopCompile()
        mode = newMode
        appState.setLastScratchpadMode(newMode)

        let nextText = scratchBuffers[newMode] ?? newMode.scratchpadStarter
        scratchBuffers[newMode] = nextText
        editorText = nextText
        savedText = scratchEditedModes.contains(newMode) ? "" : nextText
        pendingText = nil
        isDirty = scratchEditedModes.contains(newMode)
        wordCount = Self.countWords(nextText)
        cursorLine = 1
        cursorCol = 1
        topVisibleLine = 1

        // Reset mode-specific preview state
        mermaidError = nil
        mermaidZoom = 1.0
        mermaidPan = .zero
        isProblemsVisible = false
        isPDFSearchVisible = false

        updateOutlineImmediately()
        if newMode == .latex {
            prepareLatexScratchpadPreview()
        }
    }

    internal func prepareLatexScratchpadPreview() {
        let hasDocClass = editorText.contains("\\documentclass")
        if hasDocClass {
            isSnippetMode = false
            if appState.texFound {
                startCompile(announceMissingRoot: false)
            }
        } else {
            isSnippetMode = true
        }
    }

    internal func cleanupScratchBuildDir() {
        if let dir = scratchBuildDir {
            try? FileManager.default.removeItem(at: dir)
            scratchBuildDir = nil
        }
    }

    public func teardown() {
        initialLoadTask?.cancel()
        textFlushTask?.cancel()
        recoveryTask?.cancel()
        statusTask?.cancel()
        diskCheckTask?.cancel()
        fileWatchDebounce?.cancel()
        folderWatchDebounce?.cancel()
        stopWatchingFile()
        stopWatchingFolder()
        cleanupScratchBuildDir()
        latestRunID = -1
        texRunner.cancelCompile()
        if let focusObserver {
            NotificationCenter.default.removeObserver(focusObserver)
            self.focusObserver = nil
        }
    }

    /// After the window closed: SwiftUI's menu commands can keep the last focused view model alive,
    /// so drop what is heavy. Text and the current file stay untouched.
    public func releaseMemory() {
        treeGeneration += 1
        treeTask?.cancel()
        pdfDocument = nil
        compileResult = nil
        buildLogLines = []
        syncTexSpots = []
        treeEntries = []
        flatFiles = []
        directoryPaths = []
        outlineHeadings = []
        cursorCache = [:]
        quickOpenCache = nil
    }

    /// Errors raise an alert in this window; everything else goes to the status bar and VoiceOver.
    public func showToast(_ text: String, isError: Bool = false) {
        if isError {
            alert = AppAlert(title: "Something went wrong", message: text)
            return
        }
        statusTask?.cancel()
        statusMessage = text
        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue]
        )
        statusTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            self?.statusMessage = nil
        }
    }

    // MARK: - Live Editing & Outline

    /// The text the plain editor should show, including keystrokes not yet published by the debounce.
    public var liveEditorText: String { pendingText ?? editorText }

    public func onTextEdited(_ newText: String) {
        pendingText = newText
        // Flip isDirty immediately so ⌘S is never disabled during the 90 ms publish debounce.
        if !isDirty, hasActiveDocument {
            isDirty = true
        }
        textFlushTask?.cancel()
        textFlushTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 90_000_000)
            guard !Task.isCancelled else { return }
            self?.flushText()
        }
    }

    /// Applies any pending edit immediately. Saves, window closes and compile must call
    /// this first so they never write the pre-debounce buffer.
    public func flushText() {
        textFlushTask?.cancel()
        textFlushTask = nil
        guard let text = pendingText else { return }
        pendingText = nil
        if editorText != text { editorText = text }
        if isScratchpad {
            scratchBuffers[mode] = text
            let changed = text != savedText
            isDirty = changed
            if changed { scratchEditedModes.insert(mode) }
        } else {
            isDirty = currentFile != nil && text != savedText
        }
        wordCount = Self.countWords(text)
        updateOutlineImmediately()
        scheduleRecoveryCopy()
    }

    internal static func countWords(_ text: String) -> Int {
        var count = 0
        var inWord = false
        for scalar in text.unicodeScalars {
            if scalar.properties.isWhitespace {
                inWord = false
            } else if !inWord {
                inWord = true
                count += 1
            }
        }
        return count
    }

    public func onCursorChanged(line: Int, col: Int) {
        if cursorLine != line { cursorLine = line }
        if cursorCol != col { cursorCol = col }
        updateActiveOutlineHeading()
    }

    internal func updateOutlineImmediately() {
        guard mode != .mermaid, hasActiveDocument else {
            outlineHeadings = []
            activeOutlineLine = nil
            return
        }
        let headings = FileService.outlineOf(mode: mode, text: editorText)
        if headings != outlineHeadings { outlineHeadings = headings }
        updateActiveOutlineHeading()
    }

    internal func updateActiveOutlineHeading() {
        let matched = outlineHeadings.last { $0.line <= cursorLine }?.line
        if activeOutlineLine != matched {
            activeOutlineLine = matched
        }
    }

    // MARK: - Live File Watching & External Changes

    internal func startWatchingFolder() {
        stopWatchingFolder()
        guard !folder.isEmpty else { return }
        let fd = open(folder, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete],
            queue: .global(qos: .utility)
        )
        source.setEventHandler { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.folderWatchDebounce?.cancel()
                self.folderWatchDebounce = Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    guard !Task.isCancelled else { return }
                    self?.refreshTree()
                }
            }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        folderWatchSource = source
    }

    private func stopWatchingFolder() {
        folderWatchSource?.cancel()
        folderWatchSource = nil
    }

    internal func startWatchingFile(_ path: String) {
        stopWatchingFile()
        let fd = open(path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .attrib],
            queue: .global(qos: .utility)
        )
        source.setEventHandler { [weak self] in
            let flags = source.data
            Task { @MainActor [weak self] in
                guard let self, self.samePath(path, self.currentFile) else { return }
                let replaced = flags.contains(.rename) || flags.contains(.delete)
                self.fileWatchDebounce?.cancel()
                self.fileWatchDebounce = Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 150_000_000)
                    guard let self, !Task.isCancelled, self.samePath(path, self.currentFile) else { return }
                    if replaced {
                        // Atomic saves replace the vnode; re-attach the watcher to the new file.
                        self.startWatchingFile(path)
                    }
                    self.checkExternalDiskChange(for: path)
                }
            }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        fileWatchSource = source
    }

    internal func stopWatchingFile() {
        fileWatchSource?.cancel()
        fileWatchSource = nil
    }

    nonisolated internal static func diskStamp(for path: String) -> DiskStamp {
        let attrs = try? FileManager.default.attributesOfItem(atPath: path)
        return DiskStamp(
            path: path,
            modified: attrs?[.modificationDate] as? Date,
            size: attrs?[.size] as? Int
        )
    }

    internal func handleWindowFocus() {
        if !isScratchpad { refreshTree() }
        flushText()
        guard !isScratchpad, let file = currentFile else { return }
        checkExternalDiskChange(for: file)
    }

    internal func checkExternalDiskChange(for file: String) {
        let previousStamp = lastDiskStamp
        diskCheckTask?.cancel()
        diskCheckTask = Task { [weak self] in
            let outcome = await Task.detached(priority: .utility) { () -> (DiskStamp, TextFile.Contents?)? in
                let stamp = Self.diskStamp(for: file)
                if let last = previousStamp, stamp.modified != nil, last == stamp {
                    return nil
                }
                let disk = try? TextFile.read(path: file)
                return (stamp, disk)
            }.value
            guard !Task.isCancelled, let (stamp, disk) = outcome else { return }
            self?.applyExternalDiskCheck(file: file, stamp: stamp, disk: disk)
        }
    }

    private func applyExternalDiskCheck(file: String, stamp: DiskStamp, disk: TextFile.Contents?) {
        guard samePath(file, currentFile) else { return }
        flushText()
        lastDiskStamp = stamp
        guard let disk else { return }
        guard disk.text != savedText else { return }
        if isDirty { lastDiskStamp = nil }

        if isDirty, disk.text != editorText {
            let signature = "\(file)|\(disk.text.hashValue)"
            if signature != dismissedExternalSignature {
                externalChange = ExternalChange(
                    path: file,
                    text: disk.text,
                    format: disk.format,
                    signature: signature
                )
            }
            return
        }

        guard !isDirty else { return }
        textFormat = disk.format
        savedText = disk.text
        editorText = disk.text
        isDirty = false
        wordCount = Self.countWords(disk.text)
        updateOutlineImmediately()
        if mode == .latex {
            resolveLatexContext(for: file)
        }
    }

    public func reloadExternalChange() {
        guard let change = externalChange else { return }
        externalChange = nil
        dismissedExternalSignature = change.signature
        guard samePath(change.path, currentFile) else { return }
        textFormat = change.format
        savedText = change.text
        editorText = change.text
        pendingText = nil
        isDirty = false
        lastDiskStamp = Self.diskStamp(for: change.path)
        wordCount = Self.countWords(change.text)
        updateOutlineImmediately()
        RecoveryStore.remove(folder: folder, path: change.path)
        if mode == .latex {
            resolveLatexContext(for: change.path)
        }
    }

    public func keepExternalChange() {
        dismissedExternalSignature = externalChange?.signature
        externalChange = nil
    }

    // MARK: - Crash recovery

    internal func scheduleRecoveryCopy() {
        guard isDirty, currentFile != nil else { return }
        recoveryTask?.cancel()
        if Date().timeIntervalSince(lastRecoveryWrite) > 10 {
            saveRecoveryCopy()
            return
        }
        recoveryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            self?.saveRecoveryCopy()
        }
    }

    private func saveRecoveryCopy() {
        guard let file = currentFile else { return }
        let text = pendingText ?? editorText
        guard text != savedText else { return }
        lastRecoveryWrite = Date()
        RecoveryStore.write(path: file, folder: folder, text: text, format: textFormat)
    }

    internal func offerRecoveryIfNeeded(for path: String, diskText: String) {
        guard samePath(path, currentFile) else { return }
        let key = URL(fileURLWithPath: path).standardizedFileURL.path
        guard !offeredRecoveryPaths.contains(key) else { return }
        offeredRecoveryPaths.insert(key)
        guard let snapshot = RecoveryStore.load(folder: folder, path: path) else { return }
        guard snapshot.text != diskText else {
            RecoveryStore.remove(folder: folder, path: path)
            return
        }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Recover unsaved changes to \((path as NSString).lastPathComponent)?"
        alert.informativeText = "Proof found a backup from \(Self.recoveryDateFormatter.string(from: snapshot.savedAtDate))."
        alert.addButton(withTitle: "Recover")
        alert.addButton(withTitle: "Discard")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            textFormat = snapshot.format
            editorText = snapshot.text
            isDirty = snapshot.text != savedText
            wordCount = Self.countWords(snapshot.text)
            updateOutlineImmediately()
            showToast("Recovered unsaved changes")
        } else {
            RecoveryStore.remove(folder: folder, path: path)
        }
    }

    private static let recoveryDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()
}
