import AppKit
import Foundation
import Observation
import ProofCore
import SwiftUI
import UniformTypeIdentifiers

public struct AppAlert: Identifiable {
    public let id = UUID()
    public let title: String
    public let message: String
}

/// Distinguishes instant folderless scratchpads, standalone single files, and full folder projects.
public enum ProjectKind: Codable, Hashable, Sendable {
    case scratchpad(UUID)
    case singleFile(String)
    case folder(String)
}

/// Identity of a workspace window. Opening a ref that already has a window brings that window forward.
public struct ProjectRef: Codable, Hashable, Sendable {
    public let mode: WorkspaceMode
    public let kind: ProjectKind

    public init(mode: WorkspaceMode, kind: ProjectKind) {
        self.mode = mode
        self.kind = kind
    }

    public var isScratchpad: Bool {
        if case .scratchpad = kind { return true }
        return false
    }

    public var isFolder: Bool {
        if case .folder = kind { return true }
        return false
    }

    public var folder: String {
        switch kind {
        case .scratchpad: return ""
        case .singleFile(let file): return (file as NSString).deletingLastPathComponent
        case .folder(let dir): return dir
        }
    }

    public var singleFilePath: String? {
        if case .singleFile(let file) = kind { return file }
        return nil
    }
}

/// App-wide state: recents, TeX status, and the registry of open workspace windows.
/// Per-window state lives in each window's `WorkspaceViewModel`.
@MainActor
@Observable
public final class AppState {
    public static let shared = AppState()

    public var recents: [RecentProject] = []
    public var texFound: Bool = false
    public var texPath: String?
    public var showNewProjectSheet = false
    public private(set) var openWorkspaces: [UUID: WorkspaceViewModel] = [:]

    /// Set when quitting so windows closing on the way out don't wipe the saved session.
    @ObservationIgnored public var isTerminating = false

    @ObservationIgnored private let recentsKey = "cp.swift.recents"
    @ObservationIgnored private let legacySessionKey = "cp.swift.session"
    @ObservationIgnored private let sessionsKey = "cp.swift.sessions"
    @ObservationIgnored private let themeKey = "cp.swift.theme"
    @ObservationIgnored private var defaultsObserver: NSObjectProtocol?

    @ObservationIgnored private var openWindow: OpenWindowAction?
    @ObservationIgnored private var dismissWindow: DismissWindowAction?
    @ObservationIgnored private var didLaunch = false
    /// Workspaces requested before any window could open them (Finder "Open With" at launch).
    @ObservationIgnored private var queuedOpens: [(ProjectRef, String?)] = []
    /// File to show first in a folder window that is about to be created.
    @ObservationIgnored private var pendingFiles: [ProjectRef: String] = [:]

    public init() {
        loadPersistedState()
        applyTheme()
        checkTexEnvironment()
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyTheme() }
        }
    }

    public var defaultScratchpadMode: WorkspaceMode {
        let raw = UserDefaults.standard.string(forKey: AppSettings.lastScratchpadMode) ?? ""
        return WorkspaceMode(rawValue: raw) ?? .markdown
    }

    public func setLastScratchpadMode(_ mode: WorkspaceMode) {
        UserDefaults.standard.set(mode.rawValue, forKey: AppSettings.lastScratchpadMode)
    }

    /// App-level errors aren't tied to a window, so they use a modal alert.
    public func showError(_ text: String, title: String = "Something went wrong") {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.runModal()
    }

    // MARK: - Appearance

    public func applyTheme() {
        let raw = UserDefaults.standard.string(forKey: AppSettings.appearance) ?? ""
        let pref = AppThemePreference(rawValue: raw) ?? .auto
        let appearance: NSAppearance? = switch pref {
        case .auto: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
        if NSApp?.appearance != appearance { NSApp?.appearance = appearance }
    }

    // MARK: - TeX Live Status

    public func checkTexEnvironment() {
        let custom = UserDefaults.standard.string(forKey: AppSettings.texPath) ?? ""
        let override = custom.isEmpty ? nil : custom
        Task { [weak self] in
            let path = await Task.detached(priority: .utility) {
                TexService.texbin(override: override)
            }.value
            self?.texFound = (path != nil)
            self?.texPath = path
        }
    }

    /// Re-probe the filesystem (after installing MacTeX or changing the TeX folder).
    public func recheckTex() {
        Task { [weak self] in
            await Task.detached(priority: .utility) {
                _ = TexService.refreshTexbin()
            }.value
            self?.checkTexEnvironment()
        }
    }

    // MARK: - Persistence

    private func loadPersistedState() {
        let defaults = UserDefaults.standard
        if let old = defaults.string(forKey: themeKey) {
            if defaults.object(forKey: AppSettings.appearance) == nil {
                defaults.set(old, forKey: AppSettings.appearance)
            }
            defaults.removeObject(forKey: themeKey)
        }
        if let data = defaults.data(forKey: recentsKey),
           let decoded = try? JSONDecoder().decode([RecentProject].self, from: data) {
            recents = decoded
        }
    }

    /// Returns true if at least one saved session was restored.
    @discardableResult
    private func restoreLastSessionIfAvailable() -> Bool {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: AppSettings.restoreSession) else { return false }
        var sessions: [WorkspaceSession] = []
        if let data = defaults.data(forKey: sessionsKey),
           let decoded = try? JSONDecoder().decode([WorkspaceSession].self, from: data) {
            sessions = decoded
        } else if let data = defaults.data(forKey: legacySessionKey),
                  let single = try? JSONDecoder().decode(WorkspaceSession.self, from: data) {
            sessions = [single]
        }
        defaults.removeObject(forKey: legacySessionKey)
        var opened = false
        for session in sessions where !session.folder.isEmpty && FileManager.default.fileExists(atPath: session.folder) {
            enterWorkspace(mode: session.mode, folder: session.folder, file: session.file, isFolder: true)
            opened = true
        }
        return opened
    }

    private func saveSessions() {
        guard !isTerminating else { return }
        let sessions = openWorkspaces.values.compactMap { ws -> WorkspaceSession? in
            guard !ws.isScratchpad, !ws.folder.isEmpty else { return nil }
            return WorkspaceSession(mode: ws.mode, folder: ws.folder, file: ws.currentFile)
        }
        if let data = try? JSONEncoder().encode(sessions),
           UserDefaults.standard.data(forKey: sessionsKey) != data {
            UserDefaults.standard.set(data, forKey: sessionsKey)
        }
    }

    public func rememberRecent(mode: WorkspaceMode, folder: String, file: String?) {
        guard !folder.isEmpty else { return }
        var updated = recents.filter { !($0.folder == folder && $0.mode == mode && $0.file == file) }
        updated.insert(RecentProject(mode: mode, folder: folder, file: file), at: 0)
        if updated.count > 12 {
            updated = Array(updated.prefix(12))
        }
        recents = updated
        if let data = try? JSONEncoder().encode(updated),
           UserDefaults.standard.data(forKey: recentsKey) != data {
            UserDefaults.standard.set(data, forKey: recentsKey)
        }
    }

    public func removeRecent(_ recent: RecentProject) {
        recents.removeAll { $0.id == recent.id && $0.file == recent.file }
        if let data = try? JSONEncoder().encode(recents) {
            UserDefaults.standard.set(data, forKey: recentsKey)
        }
    }

    public func clearRecents() {
        recents = []
        UserDefaults.standard.removeObject(forKey: recentsKey)
    }

    // MARK: - Windows

    /// Called by every window's root view; the first call also handles Finder opens or session restore.
    public func attach(openWindow: OpenWindowAction, dismissWindow: DismissWindowAction) {
        self.openWindow = openWindow
        self.dismissWindow = dismissWindow
        guard !didLaunch else { return }
        didLaunch = true
        let queued = queuedOpens
        queuedOpens = []
        if !queued.isEmpty {
            for (ref, file) in queued {
                openRef(ref, pendingFile: file)
            }
        }
    }

    /// Opens a brand-new instant scratchpad window immediately — no folder dialog required.
    public func newScratchpad(mode: WorkspaceMode? = nil) {
        let targetMode = mode ?? defaultScratchpadMode
        let ref = ProjectRef(mode: targetMode, kind: .scratchpad(UUID()))
        openRef(ref, pendingFile: nil)
    }

    /// Opens the optional "New Project Folder…" sheet for users who want a scaffolded multi-file folder.
    public func newProject() {
        showNewProjectSheet = true
    }

    /// Opens (or focuses) a workspace window for a folder or single file.
    public func enterWorkspace(mode: WorkspaceMode, folder: String, file: String?, isFolder: Bool = true) {
        let kind: ProjectKind = if !isFolder, let file {
            .singleFile(file)
        } else {
            .folder(folder)
        }
        let ref = ProjectRef(mode: mode, kind: kind)
        openRef(ref, pendingFile: file)
    }

    private func openRef(_ ref: ProjectRef, pendingFile: String?) {
        guard let openWindow else {
            queuedOpens.append((ref, pendingFile))
            return
        }
        // Check if an existing window already owns this folder or file.
        if !ref.isScratchpad {
            if let existing = matchingWorkspace(for: ref, file: pendingFile) {
                if let pendingFile { existing.openFile(pendingFile) }
                openWindow(value: existing.initialRef)
                return
            }
        }
        if let pendingFile {
            pendingFiles[ref] = pendingFile
        }
        openWindow(value: ref)
    }

    private func matchingWorkspace(for ref: ProjectRef, file: String?) -> WorkspaceViewModel? {
        switch ref.kind {
        case .scratchpad:
            return nil
        case .singleFile(let path):
            let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
            return openWorkspaces.values.first { ws in
                guard !ws.isScratchpad, ws.mode == ref.mode, let cur = ws.currentFile else { return false }
                return URL(fileURLWithPath: cur).resolvingSymlinksInPath().path == resolved
            }
        case .folder(let dir):
            let resolved = URL(fileURLWithPath: dir).resolvingSymlinksInPath().path
            return openWorkspaces.values.first { ws in
                guard !ws.isScratchpad, ws.isFolderWorkspace, ws.mode == ref.mode else { return false }
                return URL(fileURLWithPath: ws.folder).resolvingSymlinksInPath().path == resolved
            }
        }
    }

    /// Hands a new workspace window the file it was opened for (once).
    public func takePendingFile(for ref: ProjectRef) -> String? {
        pendingFiles.removeValue(forKey: ref)
    }

    public func register(_ vm: WorkspaceViewModel) {
        openWorkspaces[vm.windowID] = vm
        pendingFiles[vm.initialRef] = nil
        saveSessions()
        if !vm.isScratchpad {
            rememberRecent(mode: vm.mode, folder: vm.folder, file: vm.currentFile)
        }
    }

    public func unregister(_ vm: WorkspaceViewModel) {
        guard openWorkspaces[vm.windowID] === vm else { return }
        openWorkspaces[vm.windowID] = nil
        saveSessions()
    }

    public func notifyFileChanged(mode: WorkspaceMode, folder: String, file: String?) {
        saveSessions()
        rememberRecent(mode: mode, folder: folder, file: file)
    }

    /// One panel for files and folders; mode comes from the file extension or folder contents.
    public func openPanel() {
        let panel = NSOpenPanel()
        panel.title = "Open"
        panel.message = "Choose a .tex, .mmd, or .md file — or a project folder."
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = WorkspaceMode.allCases
            .flatMap(\.extensions).compactMap { UTType(filenameExtension: $0) }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        openExternalPath(url.path)
    }

    /// Modes whose files appear in `folder` (shallow plus one level, skipping hidden folders).
    private func detectModes(in folder: String) -> [WorkspaceMode] {
        let fm = FileManager.default
        var found = Set<WorkspaceMode>()
        func scan(_ dir: String, depth: Int) {
            guard let names = try? fm.contentsOfDirectory(atPath: dir) else { return }
            for name in names where !name.hasPrefix(".") {
                let path = (dir as NSString).appendingPathComponent(name)
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: path, isDirectory: &isDir) else { continue }
                if isDir.boolValue {
                    if depth < 1 { scan(path, depth: depth + 1) }
                } else if let m = WorkspaceMode.mode(forPath: path) {
                    found.insert(m)
                }
            }
        }
        scan(folder, depth: 0)
        return WorkspaceMode.allCases.filter(found.contains)
    }

    private func askMode(for folder: String) -> WorkspaceMode? {
        let alert = NSAlert()
        alert.messageText = "What kind of project is “\((folder as NSString).lastPathComponent)”?"
        alert.informativeText = "Proof couldn't tell from the files inside. Pick how to open it."
        for m in WorkspaceMode.allCases { alert.addButton(withTitle: m.displayName) }
        alert.addButton(withTitle: "Cancel")
        let r = alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        return WorkspaceMode.allCases.indices.contains(r) ? WorkspaceMode.allCases[r] : nil
    }

    public func createProject(mode: WorkspaceMode, name: String, in directory: URL) {
        showNewProjectSheet = false
        let dirURL = directory.appendingPathComponent(name, isDirectory: true)
        let starter = mode.starterFile
        let fileURL = dirURL.appendingPathComponent(starter.name)
        do {
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: false)
            try FileService.atomicWriteText(path: fileURL.path, contents: starter.contents)
            enterWorkspace(mode: mode, folder: dirURL.path, file: fileURL.path, isFolder: true)
        } catch {
            showError(error.localizedDescription, title: "Couldn't create “\(name)”")
        }
    }

    public func openGettingStarted() {
        newScratchpad(mode: .markdown)
    }

    public func openExternalPath(_ path: String) {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir) else {
            showError("File no longer exists: \(path)")
            return
        }
        if isDir.boolValue {
            let modes = detectModes(in: path)
            if modes.count == 1 {
                enterWorkspace(mode: modes[0], folder: path, file: nil, isFolder: true)
            } else if let mode = askMode(for: path) {
                enterWorkspace(mode: mode, folder: path, file: nil, isFolder: true)
            }
            return
        }
        guard let mode = WorkspaceMode.mode(forPath: path) else {
            let name = (path as NSString).lastPathComponent
            showError("Proof opens .tex, .mmd, and .md files (got \(name))")
            return
        }
        let resolvedPath = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        if let ws = openWorkspaces.values.first(where: {
            guard !($0.isScratchpad), $0.isFolderWorkspace, $0.mode == mode else { return false }
            let wsRoot = URL(fileURLWithPath: $0.folder).resolvingSymlinksInPath().path
            let prefix = wsRoot.hasSuffix("/") ? wsRoot : wsRoot + "/"
            return resolvedPath.hasPrefix(prefix)
        }) {
            ws.openFile(path)
            openWindow?(value: ws.initialRef)
            return
        }
        // Single file opens cleanly without forcing a folder sidebar!
        let folder = (path as NSString).deletingLastPathComponent
        enterWorkspace(mode: mode, folder: folder, file: path, isFolder: false)
    }

    public func openRecent(_ recent: RecentProject) {
        if let file = recent.file, !file.isEmpty, FileManager.default.fileExists(atPath: file) {
            openExternalPath(file)
            return
        }
        guard FileManager.default.fileExists(atPath: recent.folder) else {
            removeRecent(recent)
            showError("\(recent.abbreviatedFolder) no longer exists")
            return
        }
        enterWorkspace(mode: recent.mode, folder: recent.folder, file: recent.file, isFolder: true)
    }
}
