import AppKit
import Foundation
import ProofCore
import UniformTypeIdentifiers

extension WorkspaceViewModel {
    // MARK: - File Tree & Selection

    internal func applyTree(_ entries: [FileEntry], flatFiles files: [String]) {
        treeEntries = entries
        flatFiles = files
        var dirs = Set<String>()
        func collect(_ list: [FileEntry]) {
            for item in list where item.isDirectory {
                dirs.insert(item.path)
                collect(item.children)
            }
        }
        collect(entries)
        directoryPaths = dirs
    }

    internal func resolveInitialFile(requested: String?, files flatFiles: [String]) -> String? {
        if let requested, flatFiles.contains(requested) {
            return requested
        }
        let primaryExts = Set(mode.primaryExtensions)
        let docs = flatFiles.filter { primaryExts.contains(($0 as NSString).pathExtension.lowercased()) }
        let sorted = docs.sorted { a, b in
            let depthA = a.components(separatedBy: "/").count
            let depthB = b.components(separatedBy: "/").count
            if depthA != depthB { return depthA < depthB }
            let isMainA = (a as NSString).lastPathComponent.hasPrefix("main.")
            let isMainB = (b as NSString).lastPathComponent.hasPrefix("main.")
            if isMainA != isMainB { return isMainA && !isMainB }
            return a < b
        }
        return sorted.first ?? flatFiles.first {
            mode.extensions.contains(($0 as NSString).pathExtension.lowercased())
        }
    }

    /// Rescans off the main actor: a project with thousands of files must not stall typing.
    public func refreshTree() {
        treeGeneration += 1
        let generation = treeGeneration
        let root = folder
        let extensions = mode.browsableExtensions
        treeTask?.cancel()
        treeTask = Task.detached(priority: .userInitiated) {
            let entries = FileService.listTree(root: root, extensions: extensions)
            guard !Task.isCancelled else { return }
            let files = FileService.flattenFiles(entries)
            await MainActor.run { [weak self] in
                guard let self, self.treeGeneration == generation else { return }
                if entries != self.treeEntries {
                    self.applyTree(entries, flatFiles: files)
                }
            }
        }
    }

    /// Checks whether `path` is a known directory from the cached tree (no main-thread stat during render).
    public func isDirectory(_ path: String) -> Bool {
        if directoryPaths.contains(path) { return true }
        if flatFiles.contains(path) { return false }
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }

    internal func samePath(_ a: String?, _ b: String?) -> Bool {
        guard let a, let b else { return false }
        if a == b { return true }
        return URL(fileURLWithPath: a).resolvingSymlinksInPath().path == URL(fileURLWithPath: b).resolvingSymlinksInPath().path
    }

    public func openFile(_ path: String, revealLine: Int? = nil) {
        if samePath(path, currentFile) {
            if let revealLine { revealLineInEditor(revealLine) }
            return
        }
        // Assets (images, PDFs) are visible in the tree but are not text buffers. Hand them
        // to the system instead of decoding them into the editor and corrupting them on save.
        guard FileService.isTextPath(path) else {
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
            return
        }
        guard confirmCloseIfNeeded() else { return }
        if let prev = currentFile {
            cursorCache[prev] = (cursorLine, cursorCol)
        }

        do {
            let contents = try TextFile.read(path: path)
            currentFile = path
            textFormat = contents.format
            savedText = contents.text
            editorText = contents.text
            pendingText = nil
            isDirty = false
            lastDiskStamp = Self.diskStamp(for: path)
            externalChange = nil
            dismissedExternalSignature = nil
            wordCount = Self.countWords(contents.text)
            startWatchingFile(path)

            if let revealLine {
                cursorLine = revealLine
                cursorCol = 1
                revealLineInEditor(revealLine)
            } else if let savedCursor = cursorCache[path] {
                cursorLine = savedCursor.line
                cursorCol = savedCursor.col
                cursorRestoreRequest = (UUID(), savedCursor.line, savedCursor.col)
            } else {
                cursorLine = 1
                cursorCol = 1
            }

            updateOutlineImmediately()
            updateActiveOutlineHeading()
            appState.notifyFileChanged(mode: mode, folder: folder, file: path)

            let openingPath = path
            let diskText = contents.text
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 150_000_000)
                guard !Task.isCancelled else { return }
                self?.offerRecoveryIfNeeded(for: openingPath, diskText: diskText)
            }

            if mode == .latex {
                resolveLatexContext(for: path)
            } else if mode == .mermaid {
                mermaidError = nil
                mermaidZoom = 1.0
                mermaidPan = .zero
            }
        } catch {
            showToast("Couldn't open \((path as NSString).lastPathComponent): \(error.localizedDescription)", isError: true)
        }
    }

    public func revealLineInEditor(_ line: Int) {
        revealRequest = (UUID(), max(1, line))
    }

    internal func clearCurrentFile() {
        stopWatchingFile()
        currentFile = nil
        editorText = ""
        savedText = ""
        pendingText = nil
        isDirty = false
        lastDiskStamp = nil
        wordCount = 0
        textFormat = .default
        externalChange = nil
        dismissedExternalSignature = nil
        outlineHeadings = []
        activeOutlineLine = nil
        rootTexPath = nil
        activePdfPath = nil
        pdfDocument = nil
        pdfPage = 1
        pdfPageCount = 0
        compileResult = nil
        buildLogLines = []
        isSnippetMode = false
        appState.notifyFileChanged(mode: mode, folder: folder, file: nil)
    }

    // MARK: - Saving & Unsaved Prompt

    private var compileOnSave: Bool {
        UserDefaults.standard.object(forKey: AppSettings.compileOnSave) as? Bool ?? true
    }

    /// Writes the buffer without triggering a build.
    internal func writeToDisk() -> Bool {
        flushText()
        guard let path = currentFile else { return true }
        guard isDirty else { return true }
        do {
            try FileService.atomicWriteText(path: path, contents: editorText, format: textFormat)
            savedText = editorText
            isDirty = false
            lastDiskStamp = Self.diskStamp(for: path)
            RecoveryStore.remove(folder: folder, path: path)
            return true
        } catch {
            showToast("Couldn't save \((path as NSString).lastPathComponent): \(error.localizedDescription)", isError: true)
            return false
        }
    }

    /// Saves an unsaved scratchpad as a single file via NSSavePanel and promotes this window in place.
    @discardableResult
    public func saveScratchpadToDisk() -> Bool {
        flushText()
        let panel = NSSavePanel()
        panel.title = "Save Document"
        panel.nameFieldStringValue = mode.defaultFileName
        panel.canCreateDirectories = true
        if let ext = mode.extensions.first, let ut = UTType(filenameExtension: ext) {
            panel.allowedContentTypes = [ut]
        }
        guard panel.runModal() == .OK, let dest = panel.url else { return false }

        do {
            try FileService.atomicWriteText(path: dest.path, contents: editorText, format: textFormat)
            cleanupScratchBuildDir()
            let parentDir = dest.deletingLastPathComponent().path
            folder = parentDir
            currentFile = dest.path
            isScratchpad = false
            isFolderWorkspace = false
            savedText = editorText
            isDirty = false
            lastDiskStamp = Self.diskStamp(for: dest.path)
            startWatchingFile(dest.path)
            startWatchingFolder()
            refreshTree()
            appState.notifyFileChanged(mode: mode, folder: parentDir, file: dest.path)
            if mode == .latex {
                rootTexPath = nil
                resolveLatexContext(for: dest.path)
                if compileOnSave {
                    startCompile(announceMissingRoot: false)
                }
            }
            showToast("Saved \(dest.lastPathComponent)")
            return true
        } catch {
            showToast("Couldn't save \(dest.lastPathComponent): \(error.localizedDescription)", isError: true)
            return false
        }
    }

    @discardableResult
    public func save() -> Bool {
        flushText()
        if isScratchpad {
            return saveScratchpadToDisk()
        }
        let wasDirty = isDirty
        guard writeToDisk() else { return false }
        if wasDirty, mode == .latex, compileOnSave {
            startCompile(announceMissingRoot: false)
        }
        return true
    }

    /// Shows a native macOS `NSAlert` if the current buffer has unsaved changes. Returns `false` if cancelled or save failed.
    public func confirmCloseIfNeeded() -> Bool {
        flushText()
        if isScratchpad {
            guard isDirty else { return true }
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Do you want to save this scratchpad?"
            alert.informativeText = "Your unsaved edits will be lost if you close without saving."
            alert.addButton(withTitle: "Save…")
            alert.addButton(withTitle: "Don't Save")
            alert.addButton(withTitle: "Cancel")

            switch alert.runModal() {
            case .alertFirstButtonReturn:
                return saveScratchpadToDisk()
            case .alertSecondButtonReturn:
                return true
            default:
                return false
            }
        }
        guard isDirty, let path = currentFile else { return true }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Do you want to save the changes you made to \((path as NSString).lastPathComponent)?"
        alert.informativeText = "Your changes will be lost if you don't save them."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel")

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            return writeToDisk()
        case .alertSecondButtonReturn:
            RecoveryStore.remove(folder: folder, path: path)
            return true
        default:
            return false
        }
    }

    // MARK: - Navigation & Task Toggling

    public func presentGoToLine() {
        guard hasActiveDocument else { return }
        goToLineText = "\(cursorLine)"
        isGoToLineVisible = true
    }

    public func commitGoToLine() {
        isGoToLineVisible = false
        guard let line = Int(goToLineText.trimmingCharacters(in: .whitespaces)), line > 0 else {
            showToast("Enter a line number", isError: true)
            return
        }
        if layout == .preview { layout = .split }
        revealLineInEditor(line)
    }

    /// A task checkbox in the Markdown preview toggles the source token in place.
    /// Goes through the editor so it is undoable with ⌘Z and updates dirty state.
    public func toggleTask(atLine line: Int, checked: Bool) {
        guard mode == .markdown, hasActiveDocument, line > 0 else { return }
        flushText()
        guard let edit = EditorTextOps.toggleMarkdownTask(in: editorText, atLine: line, checked: checked) else { return }
        editRequest = (UUID(), edit.replaceRange, edit.replacement)
    }

    // MARK: - File & Folder CRUD

    public func createNewFile(in directory: String? = nil) {
        promptText = ""
        namePrompt = NamePrompt(kind: .newFile(directory: directory ?? folder))
    }

    public func createNewFolder(in directory: String? = nil) {
        promptText = ""
        namePrompt = NamePrompt(kind: .newFolder(directory: directory ?? folder))
    }

    public func requestRename(_ path: String) {
        promptText = (path as NSString).lastPathComponent
        namePrompt = NamePrompt(kind: .rename(path: path, isDirectory: isDirectory(path)))
    }

    public func requestTrash(_ path: String) {
        trashTarget = path
    }

    public func commitNamePrompt() {
        guard let prompt = namePrompt else { return }
        namePrompt = nil
        switch prompt.kind {
        case .newFile(let directory):
            switch FileNameValidator.validateNewFileName(promptText, mode: mode) {
            case .success(let name): performCreate(name: name, in: directory)
            case .failure(let err):
                if let msg = err.errorDescription { showToast(msg, isError: true) }
            }
        case .newFolder(let directory):
            switch FileNameValidator.validateFolderName(promptText) {
            case .success(let name): performCreateFolder(name: name, in: directory)
            case .failure(let err):
                if let msg = err.errorDescription { showToast(msg, isError: true) }
            }
        case .rename(let path, let isDir):
            switch FileNameValidator.validateRename(promptText, originalPath: path, isDirectory: isDir, mode: mode) {
            case .success(let name): performRename(path, to: name, isDirectory: isDir)
            case .failure(let err):
                if let msg = err.errorDescription { showToast(msg, isError: true) }
            }
        }
    }

    private func performCreateFolder(name: String, in directory: String) {
        let url = URL(fileURLWithPath: directory).appendingPathComponent(name, isDirectory: true)
        guard !FileManager.default.fileExists(atPath: url.path) else {
            showToast("“\(name)” already exists.", isError: true)
            return
        }
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            refreshTree()
        } catch {
            showToast("Couldn't create “\(name)”: \(error.localizedDescription)", isError: true)
        }
    }

    private func performCreate(name: String, in directory: String) {
        let url = URL(fileURLWithPath: directory).appendingPathComponent(name)
        guard !FileManager.default.fileExists(atPath: url.path) else {
            showToast("“\(name)” already exists.", isError: true)
            return
        }
        let starter = mode.starterFile
        let isFirst = !flatFiles.contains { mode.primaryExtensions.contains(($0 as NSString).pathExtension.lowercased()) }
        do {
            try FileService.atomicWriteText(path: url.path, contents: isFirst ? starter.contents : "")
            refreshTree()
            openFile(url.path, revealLine: isFirst ? starter.initialLine : nil)
        } catch {
            showToast("Couldn't create “\(name)”: \(error.localizedDescription)", isError: true)
        }
    }

    private func performRename(_ path: String, to name: String, isDirectory: Bool) {
        let src = URL(fileURLWithPath: path)
        guard src.lastPathComponent != name else { return }
        let dest = src.deletingLastPathComponent().appendingPathComponent(name)
        let fm = FileManager.default
        let caseOnly = src.lastPathComponent.lowercased() == name.lowercased()
            && (try? fm.attributesOfItem(atPath: src.path)[.systemFileNumber] as? Int)
                == (try? fm.attributesOfItem(atPath: dest.path)[.systemFileNumber] as? Int)
        guard caseOnly || !fm.fileExists(atPath: dest.path) else {
            showToast("“\(name)” already exists.", isError: true)
            return
        }
        do {
            if caseOnly {
                let tmp = src.deletingLastPathComponent().appendingPathComponent(".rename-\(UUID().uuidString)")
                try fm.moveItem(at: src, to: tmp)
                do { try fm.moveItem(at: tmp, to: dest) } catch {
                    try? fm.moveItem(at: tmp, to: src)
                    throw error
                }
            } else {
                try fm.moveItem(at: src, to: dest)
            }
        } catch {
            showToast("Couldn't rename: \(error.localizedDescription)", isError: true)
            return
        }

        if isDirectory {
            let oldPrefix = path.hasSuffix("/") ? path : path + "/"
            let newPrefix = dest.path.hasSuffix("/") ? dest.path : dest.path + "/"
            if let preferred = preferredMainFile, preferred.hasPrefix(oldPrefix) {
                updatePreferredMainFile(from: preferred, to: newPrefix + preferred.dropFirst(oldPrefix.count))
            }
            if let cur = currentFile, cur.hasPrefix(oldPrefix) {
                let updated = newPrefix + cur.dropFirst(oldPrefix.count)
                cursorCache[updated] = (cursorLine, cursorCol)
                currentFile = updated
                lastDiskStamp = Self.diskStamp(for: updated)
                startWatchingFile(updated)
                RecoveryStore.remove(folder: folder, path: cur)
                scheduleRecoveryCopy()
                if mode == .latex {
                    rootTexPath = nil
                    resolveLatexContext(for: updated)
                }
                appState.notifyFileChanged(mode: mode, folder: folder, file: updated)
            }
        } else {
            updatePreferredMainFile(from: path, to: dest.path)
            if samePath(path, currentFile) {
                cursorCache[dest.path] = (cursorLine, cursorCol)
                currentFile = dest.path
                lastDiskStamp = Self.diskStamp(for: dest.path)
                startWatchingFile(dest.path)
                RecoveryStore.remove(folder: folder, path: path)
                scheduleRecoveryCopy()
                if mode == .latex {
                    rootTexPath = nil
                    resolveLatexContext(for: dest.path)
                }
                appState.notifyFileChanged(mode: mode, folder: folder, file: dest.path)
            }
        }
        refreshTree()
    }

    public func duplicateFile(_ path: String) {
        let src = URL(fileURLWithPath: path)
        let dir = src.deletingLastPathComponent()
        let stem = src.deletingPathExtension().lastPathComponent
        let ext = src.pathExtension
        var n = 1
        var dest: URL
        repeat {
            let suffix = n == 1 ? " copy" : " copy \(n)"
            dest = ext.isEmpty
                ? dir.appendingPathComponent(stem + suffix)
                : dir.appendingPathComponent(stem + suffix).appendingPathExtension(ext)
            n += 1
        } while FileManager.default.fileExists(atPath: dest.path)
        do {
            try FileManager.default.copyItem(at: src, to: dest)
            refreshTree()
            // Only open duplicated text files in the editor; don't launch Preview.app for images/PDFs.
            if FileService.isTextPath(dest.path) {
                openFile(dest.path)
            } else {
                showToast("Duplicated \(dest.lastPathComponent)")
            }
        } catch {
            showToast("Couldn't duplicate: \(error.localizedDescription)", isError: true)
        }
    }

    public func performTrash() {
        guard let path = trashTarget else { return }
        trashTarget = nil
        let wasDir = isDirectory(path)
        do {
            try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
        } catch {
            showToast("Couldn't move to Trash: \(error.localizedDescription)", isError: true)
            return
        }
        if wasDir {
            let prefix = path.hasSuffix("/") ? path : path + "/"
            if let cur = currentFile, cur.hasPrefix(prefix) {
                RecoveryStore.remove(folder: folder, path: cur)
                clearCurrentFile()
            }
            if let preferred = preferredMainFile, preferred.hasPrefix(prefix) {
                removePreferredMainFile(preferred)
            }
        } else {
            if samePath(path, currentFile) {
                clearCurrentFile()
            }
            RecoveryStore.remove(folder: folder, path: path)
            removePreferredMainFile(path)
        }
        refreshTree()
    }

    public func revealInFinder(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    // MARK: - Quick Open (⌘P)

    public var quickOpenHits: [String] {
        if let c = quickOpenCache, c.query == quickOpenQuery, c.files == flatFiles { return c.hits }
        let hits = FileService.fuzzyFilter(query: quickOpenQuery, files: flatFiles, rootFolder: folder)
        quickOpenCache = (quickOpenQuery, flatFiles, hits)
        return hits
    }

    public func toggleQuickOpen() {
        quickOpenQuery = ""
        quickOpenSelection = 0
        isQuickOpenVisible.toggle()
    }
}
