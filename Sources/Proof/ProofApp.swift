import AppKit
import ProofCore
import SwiftUI

@main
public struct ProofApp: App {
    @NSApplicationDelegateAdaptor(ProofAppDelegate.self) private var appDelegate
    private let appState = AppState.shared

    public init() { AppSettings.registerDefaults() }

    public var body: some Scene {
        // Scratchpad-first: launches straight into a live editor + preview window with zero folder gate.
        WindowGroup(id: "project", for: ProjectRef.self) { $ref in
            ProjectWindow(ref: ref, appState: appState)
        } defaultValue: {
            ProjectRef(mode: AppState.shared.defaultScratchpadMode, kind: .scratchpad(UUID()))
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 820)
        .defaultLaunchBehavior(.presented)
        .restorationBehavior(.disabled)
        .commands { AppCommands(appState: appState) }

        Settings { SettingsView(appState: appState) }
    }
}

private struct AppCommands: Commands {
    var appState: AppState
    @FocusedValue(WorkspaceViewModel.self) private var workspace

    private var isLatex: Bool { workspace?.mode == .latex }
    private var canZoom: Bool { workspace?.mode == .latex || workspace?.mode == .mermaid }
    private func layoutButton(_ title: String, _ layout: EditorLayout, _ key: KeyEquivalent) -> some View {
        Button {
            workspace?.setLayout(layout)
        } label: {
            if workspace?.layout == layout { Label(title, systemImage: "checkmark") } else { Text(title) }
        }
        .keyboardShortcut(key, modifiers: [.command, .option])
        .disabled(workspace == nil)
    }

    var body: some Commands {
        // Grouped so the top-level CommandsBuilder stays within the 10-item
        // buildBlock limit of older SDKs (the CI toolchain).
        Group {
            SidebarCommands()
            ToolbarCommands()
            TextEditingCommands()
        }

        CommandGroup(after: .appInfo) {
            Button("Check for Updates…") { UpdateController.shared.checkForUpdates() }
        }

        CommandGroup(replacing: .newItem) {
            Button("New Scratchpad") { appState.newScratchpad() }
                .keyboardShortcut("n", modifiers: .command)
            Menu("New Scratchpad As") {
                ForEach(WorkspaceMode.allCases) { mode in
                    Button(mode.displayName) { appState.newScratchpad(mode: mode) }
                }
            }
            Button("New Project Folder…") { appState.newProject() }
                .keyboardShortcut("n", modifiers: [.command, .option, .shift])
            Button("New File in Folder") { workspace?.createNewFile() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(workspace == nil || workspace?.isScratchpad == true)
            Divider()
            Button("Open…") { appState.openPanel() }
                .keyboardShortcut("o", modifiers: .command)
            Menu("Open Recent") {
                ForEach(appState.recents) { recent in
                    Button(recent.displayLabel) { appState.openRecent(recent) }
                }
                Divider()
                Button("Clear Menu") { appState.clearRecents() }
                    .disabled(appState.recents.isEmpty)
            }
            Button("Open Quickly…") { workspace?.toggleQuickOpen() }
                .keyboardShortcut("o", modifiers: [.command, .shift])
                .disabled(workspace == nil || workspace?.isScratchpad == true)
        }

        CommandGroup(replacing: .saveItem) {
            Button(workspace?.isScratchpad == true ? "Save…" : "Save") { workspace?.save() }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(workspace == nil || (workspace?.isScratchpad == false && workspace?.isDirty != true))
            Button("Export…") { workspace?.export() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(workspace == nil)
            Divider()
            // Replacing .saveItem also removes the system Close item, so restore it.
            Button("Close Window") { NSApp.keyWindow?.performClose(nil) }
                .keyboardShortcut("w", modifiers: .command)
        }

        CommandGroup(replacing: .printItem) {
            Button("Print…") { workspace?.printPDF() }
                .keyboardShortcut("p", modifiers: .command)
                .disabled(workspace?.canPrintPDF != true)
        }

        CommandGroup(replacing: .sidebar) {
            Button(workspace?.isSidebarVisible == true ? "Hide Sidebar" : "Show Sidebar") {
                workspace?.isSidebarVisible.toggle()
            }
            .keyboardShortcut("s", modifiers: [.command, .control])
            .disabled(workspace == nil)
        }

        CommandGroup(after: .sidebar) {
            Button("Go to Line…") { workspace?.presentGoToLine() }
                .keyboardShortcut("l", modifiers: .command)
                .disabled(workspace?.hasActiveDocument != true)
            Divider()
            Button(workspace?.isProblemsVisible == true ? "Hide Problems" : "Show Problems") {
                workspace?.toggleProblems()
            }
            .keyboardShortcut("m", modifiers: [.command, .shift])
            .disabled(!isLatex)
            Divider()
            layoutButton("Editor Only", .editor, "1")
            layoutButton("Editor and Preview", .split, "2")
            layoutButton("Preview Only", .preview, "3")
            Divider()
            Button("Zoom In") { workspace?.zoom(.zoomIn) }
                .keyboardShortcut("=", modifiers: .command)
                .disabled(!canZoom)
            Button("Zoom Out") { workspace?.zoom(.zoomOut) }
                .keyboardShortcut("-", modifiers: .command)
                .disabled(!canZoom)
            Button("Fit Width") { workspace?.zoom(.fitWidth) }
                .keyboardShortcut("0", modifiers: .command)
                .disabled(!isLatex)
            Button("Fit Page") { workspace?.zoom(.fitPage) }
                .keyboardShortcut("9", modifiers: .command)
                .disabled(!isLatex)
            Button("Actual Size") { workspace?.zoom(.actualSize) }
                .keyboardShortcut("1", modifiers: .command)
                .disabled(!canZoom)
        }

        CommandMenu("Build") {
            Button(workspace?.isCompiling == true ? "Stop Compiling" : "Compile") {
                workspace?.compileOrStop()
            }
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(!isLatex)
            Button("Stop") { workspace?.stopCompile() }
                .keyboardShortcut(".", modifiers: .command)
                .disabled(!isLatex || workspace?.isCompiling != true)
            Divider()
            Button("Set as Main File") {
                if let file = workspace?.currentFile { workspace?.setAsMainFile(file) }
            }
            .disabled(!isLatex || workspace?.currentFile == nil || workspace?.isScratchpad == true)
            Button("Show in PDF") { workspace?.syncForward() }
                .keyboardShortcut("j", modifiers: [.command, .option])
                .disabled(!isLatex)
            Divider()
            Button("Find in PDF") { workspace?.togglePDFSearch() }
                .keyboardShortcut("f", modifiers: [.command, .option])
                .disabled(!isLatex || workspace?.pdfDocument == nil)
            Button("Find Next in PDF") { workspace?.findInPDF(forward: true) }
                .keyboardShortcut("g", modifiers: [.command, .option])
                .disabled(!isLatex || workspace?.pdfDocument == nil)
            Button("Find Previous in PDF") { workspace?.findInPDF(forward: false) }
                .keyboardShortcut("g", modifiers: [.command, .option, .shift])
                .disabled(!isLatex || workspace?.pdfDocument == nil)
            Divider()
            Button("Next Problem") { workspace?.nextProblem() }
                .keyboardShortcut("'", modifiers: .command)
                .disabled(!isLatex || (workspace?.problemCount ?? 0) == 0)
            Button("Previous Problem") { workspace?.previousProblem() }
                .keyboardShortcut("'", modifiers: [.command, .shift])
                .disabled(!isLatex || (workspace?.problemCount ?? 0) == 0)
            Divider()
            Button("Clean Build Files…") { workspace?.cleanBuild() }
                .keyboardShortcut("k", modifiers: [.command, .shift])
                .disabled(!isLatex || workspace?.isScratchpad == true)
        }

        CommandGroup(replacing: .help) {
            Button("New Getting Started Scratchpad") { appState.openGettingStarted() }
            // Plain Button (no `if let`) — conditional content in CommandsBuilder
            // isn't supported by every SDK version used in CI.
            Button("Get MacTeX…") {
                if let url = URL(string: "https://www.tug.org/mactex/") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }
}

/// One workspace window (scratchpad, single file, or folder). Lazily constructs and owns its view model.
private struct ProjectWindow: View {
    let ref: ProjectRef
    let appState: AppState
    @State private var viewModel: WorkspaceViewModel?

    var body: some View {
        Group {
            if let viewModel {
                WorkspaceView(viewModel: viewModel, appState: appState)
            } else {
                Color(nsColor: .textBackgroundColor)
            }
        }
        .attachingWindowActions(appState)
        .openingDroppedFiles(appState)
        .onAppear {
            if viewModel == nil {
                let vm = WorkspaceViewModel(
                    ref: ref,
                    initialFile: appState.takePendingFile(for: ref),
                    appState: appState
                )
                viewModel = vm
                appState.register(vm)
            } else if let viewModel {
                appState.register(viewModel)
            }
        }
    }
}

private extension View {
    /// Gives AppState the window actions so menus, Finder and the Dock can open windows.
    func attachingWindowActions(_ appState: AppState) -> some View {
        modifier(WindowActionsAttacher(appState: appState))
    }

    func openingDroppedFiles(_ appState: AppState) -> some View {
        modifier(FileDropTarget(appState: appState))
    }
}

private struct WindowActionsAttacher: ViewModifier {
    let appState: AppState
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    func body(content: Content) -> some View {
        content.onAppear { appState.attach(openWindow: openWindow, dismissWindow: dismissWindow) }
    }
}

private struct FileDropTarget: ViewModifier {
    let appState: AppState
    @State private var targeted = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if targeted {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.accentColor, lineWidth: 3)
                        .padding(6)
                        .allowsHitTesting(false)
                }
            }
            .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
                for provider in providers {
                    _ = provider.loadObject(ofClass: URL.self) { url, _ in
                        if let path = url?.path {
                            Task { @MainActor in appState.openExternalPath(path) }
                        }
                    }
                }
                return true
            }
    }
}

@MainActor
public final class ProofAppDelegate: NSObject, NSApplicationDelegate {
    private var appState: AppState { .shared }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        // The .app's CFBundleIconFile already sets the Dock icon; only `swift run` needs it loaded by hand.
        if Bundle.main.object(forInfoDictionaryKey: "CFBundleIconFile") == nil,
           let iconURL = Bundle.module.resourceURL?.appendingPathComponent("Resources/AppIcon.icns"),
           let iconImage = NSImage(contentsOf: iconURL) {
            NSApp.applicationIconImage = iconImage
        }
        NSApp.activate(ignoringOtherApps: true)
        Task { await UpdateController.shared.checkIfDue() }
    }

    public func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.isFileURL {
            appState.openExternalPath(url.path)
        }
    }

    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { appState.newScratchpad() }
        return false
    }

    public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let workspaces = Array(appState.openWorkspaces.values)
        for ws in workspaces {
            guard ws.confirmCloseIfNeeded() else { return .terminateCancel }
        }
        appState.isTerminating = true
        workspaces.forEach { $0.teardown() }
        return .terminateNow
    }
}
