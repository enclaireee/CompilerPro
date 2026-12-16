import AppKit
import ProofCore
import SwiftUI

/// Responsive macOS 26 Liquid Glass top bar.
/// Uses a single-row HStack (never ZStack overlays) with width-aware compaction so
/// controls NEVER overlap or clip at any window or sidebar width.
struct LiquidGlassTopBar: View {
    @Bindable var viewModel: WorkspaceViewModel
    var appState: AppState
    @Binding var columnVisibility: NavigationSplitViewVisibility

    @State private var showWorkspaceHub = false
    @State private var isFullScreen = false

    private var isSidebarVisible: Bool {
        columnVisibility != .detailOnly
    }

    private var leadingPadding: CGFloat {
        (isSidebarVisible || isFullScreen) ? 14 : 74
    }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let isCompact = width < 920
            let isUltraCompact = width < 720

            ZStack {
                WindowDragArea()

                HStack(spacing: 10) {
                    // MARK: Leading — Sidebar toggle + Workspace Hub pill
                    GlassEffectContainer(spacing: 8) {
                        HStack(spacing: 8) {
                            TopBarIconButton(
                                systemImage: "sidebar.leading",
                                help: isSidebarVisible ? "Hide Sidebar (⌃⌘S)" : "Show Sidebar (⌃⌘S)",
                                isActive: isSidebarVisible
                            ) {
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                                    columnVisibility = isSidebarVisible ? .detailOnly : .all
                                }
                            }
                            .glassEffect(.regular.interactive(), in: Circle())

                            Button {
                                showWorkspaceHub.toggle()
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: viewModel.isScratchpad ? "square.and.pencil" : (viewModel.isFolderWorkspace ? "folder.fill" : "doc.text.fill"))
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(viewModel.mode.brandTint)
                                    if !isUltraCompact {
                                        Text(viewModel.windowTitle)
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                    }
                                    if viewModel.isDirty {
                                        Circle()
                                            .fill(viewModel.mode.brandTint)
                                            .frame(width: 5.5, height: 5.5)
                                    }
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 9, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, isUltraCompact ? 10 : 12)
                                .frame(height: 32)
                                .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .glassEffect(.regular.interactive(), in: Capsule())
                            .help("Workspaces, Recents & Open…")
                            .popover(isPresented: $showWorkspaceHub, arrowEdge: .bottom) {
                                WorkspaceHubPopover(
                                    viewModel: viewModel,
                                    appState: appState,
                                    dismiss: { showWorkspaceHub = false }
                                )
                            }
                        }
                    }
                    // Clear macOS traffic-light buttons only in windowed mode when sidebar is collapsed.
                    .padding(.leading, leadingPadding)

                    Spacer(minLength: 8)

                    // MARK: Center — Mode Chooser (in HStack flow so overlap is impossible)
                    if viewModel.isScratchpad {
                        ModeChooserGlassPill(
                            selection: viewModel.mode,
                            compact: isCompact,
                            iconsOnly: isUltraCompact,
                            onSelect: { viewModel.switchScratchpadMode(to: $0) }
                        )
                        .layoutPriority(1)

                        Spacer(minLength: 8)
                    }

                    // MARK: Trailing — Layout pill + Save + Mode Actions
                    GlassEffectContainer(spacing: 8) {
                        HStack(spacing: 8) {
                            LayoutGlassPill(selection: $viewModel.layout)

                            if viewModel.isScratchpad {
                                Button {
                                    viewModel.save()
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: "square.and.arrow.down")
                                            .font(.system(size: 12, weight: .medium))
                                        if viewModel.isDirty && !isCompact {
                                            Text("Save")
                                                .font(.system(size: 12, weight: .semibold))
                                        }
                                    }
                                    .foregroundStyle(viewModel.isDirty ? viewModel.mode.brandTint : .primary)
                                    .padding(.horizontal, (viewModel.isDirty && !isCompact) ? 11 : 10)
                                    .frame(height: 32)
                                    .contentShape(Capsule())
                                }
                                .buttonStyle(.plain)
                                .glassEffect(
                                    viewModel.isDirty
                                        ? .regular.tint(viewModel.mode.brandTint.opacity(0.18)).interactive()
                                        : .regular.interactive(),
                                    in: Capsule()
                                )
                                .help("Save to Disk… (⌘S)")
                            }

                            modeActions(compact: isCompact)
                        }
                    }
                    .padding(.trailing, 14)
                }
            }
        }
        .frame(height: 52)
        .background(FullScreenObserver(isFullScreen: $isFullScreen))
    }

    @ViewBuilder
    private func modeActions(compact: Bool) -> some View {
        switch viewModel.mode {
        case .latex:
            // Primary Compile / Stop glass capsule
            Button {
                viewModel.compileOrStop()
            } label: {
                HStack(spacing: 5) {
                    if viewModel.isCompiling {
                        ProgressView()
                            .controlSize(.mini)
                    } else {
                        Image(systemName: "play.fill")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    if !compact {
                        Text(viewModel.isCompiling ? "Stop" : "Compile")
                            .font(.system(size: 12, weight: .semibold))
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, compact ? 11 : 13)
                .frame(height: 32)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .glassEffect(
                .regular.tint(viewModel.isCompiling ? .red : viewModel.mode.brandTint).interactive(),
                in: Capsule()
            )
            .help(viewModel.isCompiling ? "Stop Compiling (⌘.)" : "Compile PDF (⌘↩)")

            // Grouped utilities glass capsule (Find · Zoom · Problems · Export)
            HStack(spacing: 2) {
                TopBarPillButton(
                    systemImage: "magnifyingglass",
                    help: "Find in PDF (⌥⌘F)",
                    isActive: viewModel.isPDFSearchVisible,
                    disabled: viewModel.pdfDocument == nil
                ) {
                    viewModel.togglePDFSearch()
                }

                if viewModel.pdfDocument != nil {
                    GlassZoomMenu(
                        scale: viewModel.zoomScale,
                        showsFitModes: true,
                        onCommand: { viewModel.zoom($0) }
                    )
                }

                Button {
                    viewModel.toggleProblems()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "exclamationmark.triangle")
                            .symbolVariant(viewModel.isProblemsVisible ? .fill : .none)
                            .font(.system(size: 12, weight: .medium))
                        if viewModel.problemCount > 0 {
                            Text("\(viewModel.problemCount)")
                                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        }
                    }
                    .foregroundStyle(
                        viewModel.errorCount > 0
                            ? Color.red
                            : (viewModel.isProblemsVisible ? viewModel.mode.brandTint : Color.primary)
                    )
                    .padding(.horizontal, 7)
                    .frame(height: 26)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Show or Hide Problems (⇧⌘M)")

                TopBarPillButton(
                    systemImage: "square.and.arrow.up",
                    help: "Export PDF… (⇧⌘E)",
                    disabled: viewModel.activePdfPath == nil
                ) {
                    viewModel.export()
                }
            }
            .padding(.horizontal, 4)
            .frame(height: 32)
            .glassEffect(.regular, in: Capsule())

        case .mermaid:
            HStack(spacing: 2) {
                GlassZoomMenu(
                    scale: viewModel.zoomScale,
                    showsFitModes: false,
                    onCommand: { viewModel.zoom($0) }
                )

                Menu {
                    Button("Export SVG…") { viewModel.exportMermaid(format: "svg") }
                    Button("Export PNG (2×)…") { viewModel.exportMermaid(format: "png") }
                    Divider()
                    Toggle("White Background", isOn: $viewModel.mermaidWhiteExport)
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 12, weight: .medium))
                        .frame(width: 28, height: 26)
                        .contentShape(Capsule())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Export Diagram (⇧⌘E)")
            }
            .padding(.horizontal, 5)
            .frame(height: 32)
            .glassEffect(.regular, in: Capsule())

        case .markdown:
            TopBarIconButton(
                systemImage: "square.and.arrow.up",
                help: "Export PDF… (⇧⌘E)",
                disabled: !viewModel.hasActiveDocument
            ) {
                viewModel.export()
            }
            .glassEffect(.regular.interactive(), in: Circle())
        }
    }
}

// MARK: - Redesigned Liquid Glass Mode Chooser

private struct ModeChooserGlassPill: View {
    let selection: WorkspaceMode
    let compact: Bool
    let iconsOnly: Bool
    let onSelect: (WorkspaceMode) -> Void
    @Namespace private var thumbNamespace
    @State private var hovered: WorkspaceMode?

    var body: some View {
        HStack(spacing: 2) {
            ForEach(WorkspaceMode.allCases) { mode in
                let isSelected = mode == selection
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        onSelect(mode)
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: mode.symbolName)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(isSelected ? mode.brandTint : .secondary)
                        if !iconsOnly {
                            Text(mode.shortLabel)
                                .font(.system(size: compact ? 11.5 : 12.5, weight: isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? .primary : .secondary)
                                .lineLimit(1)
                                .fixedSize()
                        }
                    }
                    .padding(.horizontal, iconsOnly ? 10 : (compact ? 9 : 12))
                    .frame(height: 26)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(mode.brandTint.opacity(0.18))
                                .overlay(
                                    Capsule()
                                        .strokeBorder(mode.brandTint.opacity(0.36), lineWidth: 0.75)
                                )
                                .matchedGeometryEffect(id: "activeModeThumb", in: thumbNamespace)
                        } else if hovered == mode {
                            Capsule()
                                .fill(Color.primary.opacity(0.06))
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .onHover { over in
                    hovered = over ? mode : (hovered == mode ? nil : hovered)
                }
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .help("Switch to \(mode.displayName)")
            }
        }
        .padding(3)
        .frame(height: 32)
        .fixedSize(horizontal: true, vertical: false)
        .glassEffect(.regular, in: Capsule())
    }
}

// MARK: - Liquid Glass Layout Pill

private struct LayoutGlassPill: View {
    @Binding var selection: EditorLayout
    @Namespace private var layoutNamespace
    @State private var hovered: EditorLayout?

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(EditorLayout.allCases.enumerated()), id: \.element) { idx, layout in
                let isSelected = selection == layout
                Button {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.84)) {
                        selection = layout
                    }
                } label: {
                    Image(systemName: layout.symbolName)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(isSelected ? .primary : .secondary)
                        .frame(width: 28, height: 26)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(Color.primary.opacity(0.14))
                                    .matchedGeometryEffect(id: "activeLayoutThumb", in: layoutNamespace)
                            } else if hovered == layout {
                                Capsule()
                                    .fill(Color.primary.opacity(0.06))
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .onHover { over in
                    hovered = over ? layout : (hovered == layout ? nil : hovered)
                }
                .help("\(layout.title) (⌥⌘\(idx + 1))")
                .accessibilityLabel(layout.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(3)
        .frame(height: 32)
        .fixedSize(horizontal: true, vertical: false)
        .glassEffect(.regular, in: Capsule())
    }
}

// MARK: - Compact Glass Zoom Menu (clean right-aligned label, no flipped chevron)

private struct GlassZoomMenu: View {
    let scale: CGFloat
    let showsFitModes: Bool
    let onCommand: (PDFZoomCommand) -> Void

    private var percent: String { "\(Int((scale * 100).rounded()))%" }

    var body: some View {
        Menu {
            Button("Zoom In") { onCommand(.zoomIn) }
            Button("Zoom Out") { onCommand(.zoomOut) }
            Divider()
            if showsFitModes {
                Button("Fit Width") { onCommand(.fitWidth) }
                Button("Fit Page") { onCommand(.fitPage) }
                Button("Actual Size") { onCommand(.actualSize) }
                Divider()
            }
            ForEach([50, 75, 100, 125, 150, 200], id: \.self) { p in
                Button("\(p)%") { onCommand(.set(CGFloat(p) / 100)) }
            }
        } label: {
            Text(percent)
                .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                .foregroundStyle(.primary)
                .padding(.horizontal, 6)
                .frame(height: 26)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Zoom Level")
    }
}

// MARK: - Helper Controls

private struct TopBarIconButton: View {
    let systemImage: String
    let help: String
    var isActive: Bool = false
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(
                    disabled
                        ? Color.secondary.opacity(0.4)
                        : (isActive ? Color.accentColor : Color.primary)
                )
                .frame(width: 32, height: 32)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(help)
        .accessibilityLabel(help)
    }
}

private struct TopBarPillButton: View {
    let systemImage: String
    let help: String
    var isActive: Bool = false
    var disabled: Bool = false
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(
                    disabled
                        ? Color.secondary.opacity(0.4)
                        : (isActive ? Color.accentColor : Color.primary)
                )
                .frame(width: 28, height: 26)
                .background(
                    Capsule()
                        .fill(
                            isActive
                                ? Color.accentColor.opacity(0.16)
                                : (isHovering && !disabled ? Color.primary.opacity(0.08) : Color.clear)
                        )
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { isHovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Allows dragging the window from empty regions of the custom Liquid Glass top bar.
private struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
    }
}

/// Tracks whether the hosting NSWindow is in native macOS full-screen mode (where traffic lights hide).
private struct FullScreenObserver: NSViewRepresentable {
    @Binding var isFullScreen: Bool

    final class Coordinator {
        var onChange: (Bool) -> Void
        private var observers: [NSObjectProtocol] = []
        private weak var observedWindow: NSWindow?

        init(onChange: @escaping (Bool) -> Void) {
            self.onChange = onChange
        }

        func attach(to window: NSWindow) {
            guard observedWindow !== window else { return }
            detach()
            observedWindow = window
            let initial = window.styleMask.contains(.fullScreen)
            DispatchQueue.main.async { [onChange] in onChange(initial) }

            let nc = NotificationCenter.default
            observers.append(nc.addObserver(forName: NSWindow.willEnterFullScreenNotification, object: window, queue: .main) { [weak self] _ in
                self?.onChange(true)
            })
            observers.append(nc.addObserver(forName: NSWindow.willExitFullScreenNotification, object: window, queue: .main) { [weak self] _ in
                self?.onChange(false)
            })
            observers.append(nc.addObserver(forName: NSWindow.didEnterFullScreenNotification, object: window, queue: .main) { [weak self] _ in
                self?.onChange(true)
            })
            observers.append(nc.addObserver(forName: NSWindow.didExitFullScreenNotification, object: window, queue: .main) { [weak self] _ in
                self?.onChange(false)
            })
        }

        func detach() {
            observers.forEach { NotificationCenter.default.removeObserver($0) }
            observers.removeAll()
            observedWindow = nil
        }

        deinit { detach() }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator { value in
            if isFullScreen != value { isFullScreen = value }
        }
    }

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.onChange = { value in
            if isFullScreen != value { isFullScreen = value }
        }
        DispatchQueue.main.async { [weak nsView] in
            if let window = nsView?.window {
                context.coordinator.attach(to: window)
            }
        }
    }
}
