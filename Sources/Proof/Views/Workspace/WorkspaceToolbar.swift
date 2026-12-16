import ProofCore
import SwiftUI

struct WorkspaceToolbar: ToolbarContent {
    @Bindable var viewModel: WorkspaceViewModel
    var appState: AppState
    @State private var showWorkspaceHub = false

    var body: some ToolbarContent {
        // Leading: Workspace Hub popover (Recents, Open File/Folder, New Scratchpad, New Project Folder)
        ToolbarItem(placement: .navigation) {
            Button {
                showWorkspaceHub.toggle()
            } label: {
                Label("Workspaces & Recents", systemImage: viewModel.isScratchpad ? "square.and.pencil" : "folder")
            }
            .help("Workspaces, Recents & Open…")
            .popover(isPresented: $showWorkspaceHub, arrowEdge: .bottom) {
                WorkspaceHubPopover(
                    viewModel: viewModel,
                    appState: appState,
                    dismiss: { showWorkspaceHub = false }
                )
            }
        }

        // Center: Native segmented Mode Switcher in Scratchpad mode (no double-glass nesting!),
        // or Layout Switcher in File/Folder mode.
        ToolbarItem(placement: .principal) {
            if viewModel.isScratchpad {
                Picker(
                    "Mode",
                    selection: Binding(
                        get: { viewModel.mode },
                        set: { viewModel.switchScratchpadMode(to: $0) }
                    )
                ) {
                    ForEach(WorkspaceMode.allCases) { mode in
                        Label(mode.shortLabel, systemImage: mode.symbolName)
                            .tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 248)
                .help("Switch scratchpad between LaTeX, Mermaid, and Markdown")
                .accessibilityLabel("Scratchpad Mode")
            } else {
                layoutPicker
            }
        }

        // Trailing: Compact, well-spaced actions that never crowd or overflow.
        if viewModel.isScratchpad {
            ToolbarItem(placement: .primaryAction) {
                layoutPicker
            }

            ToolbarItem(placement: .primaryAction) {
                Button {
                    viewModel.save()
                } label: {
                    Label("Save", systemImage: "square.and.arrow.down")
                }
                .help("Save to Disk… (⌘S)")
            }
        }

        if viewModel.mode == .latex {
            ToolbarItemGroup(placement: .primaryAction) {
                if viewModel.isCompiling {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("Compiling")
                }
                Button {
                    viewModel.compileOrStop()
                } label: {
                    Label(
                        viewModel.isCompiling ? "Stop" : "Compile",
                        systemImage: viewModel.isCompiling ? "stop.fill" : "play.fill"
                    )
                }
                .help(viewModel.isCompiling ? "Stop (⌘.)" : "Compile PDF (⌘↩)")
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    viewModel.togglePDFSearch()
                } label: {
                    Label("Find in PDF", systemImage: "magnifyingglass")
                        .symbolVariant(viewModel.isPDFSearchVisible ? .fill : .none)
                }
                .help("Find in PDF (⌥⌘F)")
                .disabled(viewModel.pdfDocument == nil)

                ZoomControl(scale: viewModel.zoomScale, onCommand: { viewModel.zoom($0) })
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    viewModel.toggleProblems()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "exclamationmark.triangle")
                            .symbolVariant(viewModel.isProblemsVisible ? .fill : .none)
                        if viewModel.problemCount > 0 {
                            Text("\(viewModel.problemCount)")
                                .font(.caption.monospacedDigit().weight(.semibold))
                        }
                    }
                }
                .help("Show or Hide Problems (⇧⌘M)")
                .accessibilityLabel(viewModel.problemCount > 0 ? "Problems, \(viewModel.problemCount)" : "Problems")

                Button {
                    viewModel.export()
                } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
                .help("Export PDF… (⇧⌘E)")
            }

        } else if viewModel.mode == .mermaid {
            ToolbarItemGroup(placement: .primaryAction) {
                ZoomControl(scale: viewModel.zoomScale, onCommand: { viewModel.zoom($0) }, showsFitModes: false)

                Menu {
                    Button("SVG") { viewModel.exportMermaid(format: "svg") }
                    Button("PNG (2×)") { viewModel.exportMermaid(format: "png") }
                    Divider()
                    Toggle("White Background", isOn: $viewModel.mermaidWhiteExport)
                } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
                .help("Export Diagram (⇧⌘E)")
            }
        } else if viewModel.mode == .markdown {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    viewModel.export()
                } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
                .help("Export PDF… (⇧⌘E)")
                .disabled(!viewModel.hasActiveDocument)
            }
        }
    }

    private var layoutPicker: some View {
        Picker("Layout", selection: $viewModel.layout) {
            ForEach(EditorLayout.allCases, id: \.self) { layout in
                Label(layout.title, systemImage: layout.symbolName)
                    .labelStyle(.iconOnly)
                    .help("\(layout.title) (⌥⌘\(index(of: layout)))")
                    .tag(layout)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 108)
        .help("Editor, Split or Preview (⌥⌘1, ⌥⌘2, ⌥⌘3)")
        .accessibilityLabel("Layout")
    }

    private func index(of layout: EditorLayout) -> Int {
        (EditorLayout.allCases.firstIndex(of: layout) ?? 0) + 1
    }
}
