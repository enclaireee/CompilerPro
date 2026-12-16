import ProofCore
import SwiftUI

/// Floating Liquid Glass status HUD hovering unobtrusively at the bottom-trailing edge.
struct StatusBar: View {
    var viewModel: WorkspaceViewModel

    var body: some View {
        GlassGroup(spacing: 10) {
            HStack(spacing: 10) {
                if let message = viewModel.statusMessage {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(viewModel.mode.brandTint)
                        Text(message)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .frame(maxWidth: 320, alignment: .leading)
                    .liquidGlassCapsule(shadowRadius: 8)
                    .transition(.opacity.combined(with: .scale(scale: 0.95)))
                }

                Spacer(minLength: 12)
                    .allowsHitTesting(false)

                if hasTrailingStatus {
                    trailingPill
                }

                if viewModel.hasActiveDocument {
                    metricsPill
                }
            }
        }
        .animation(.spring(response: 0.24, dampingFraction: 0.86), value: viewModel.statusMessage)
        .onChange(of: outcome) { _, new in
            if let new { AccessibilityNotification.Announcement(new).post() }
        }
    }

    private var metricsPill: some View {
        HStack(spacing: 8) {
            if viewModel.isScratchpad {
                Button {
                    viewModel.save()
                } label: {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(viewModel.isDirty ? viewModel.mode.brandTint : Color.secondary.opacity(0.45))
                            .frame(width: 6, height: 6)
                        Text(viewModel.isDirty ? "Unsaved" : "Scratchpad")
                            .foregroundStyle(viewModel.isDirty ? .primary : .secondary)
                    }
                }
                .buttonStyle(.plain)
                .help("Save scratchpad to disk (⌘S)")

                dotSeparator
            }

            Text("Ln \(viewModel.cursorLine), Col \(viewModel.cursorCol)")
                .monospacedDigit()

            if viewModel.mode != .mermaid {
                dotSeparator
                Text(wordsLabel)
                    .monospacedDigit()
            }

            if !viewModel.isScratchpad {
                dotSeparator
                Text("\(viewModel.textFormat.encoding.displayName) · \(viewModel.textFormat.lineEnding.displayName)")
                    .monospacedDigit()
                    .help("Text encoding and line endings")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, 13)
        .padding(.vertical, 6)
        .liquidGlassCapsule(shadowRadius: 8)
    }

    private var dotSeparator: some View {
        Text("·")
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
    }

    private var hasTrailingStatus: Bool {
        switch viewModel.mode {
        case .latex:
            return (!viewModel.isSnippetMode && !viewModel.isScratchpad && viewModel.rootTexPath != nil)
                || viewModel.isCompiling
                || viewModel.isSnippetMode
                || (viewModel.compileResult != nil && viewModel.compileResult?.cancelled == false)
        case .mermaid:
            return viewModel.mermaidError != nil
        case .markdown:
            return false
        }
    }

    private var trailingPill: some View {
        HStack(spacing: 8) {
            switch viewModel.mode {
            case .latex:
                if !viewModel.isSnippetMode, !viewModel.isScratchpad, let root = viewModel.rootTexPath {
                    Button {
                        viewModel.revealMainFile()
                    } label: {
                        Label((root as NSString).lastPathComponent, systemImage: "scope")
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .help("Open main file — \(viewModel.relativePath(root))")
                }
                if viewModel.isCompiling {
                    HStack(spacing: 5) {
                        ProgressView().controlSize(.mini)
                        Text("Compiling…")
                    }
                    .accessibilityElement(children: .combine)
                } else if viewModel.isSnippetMode {
                    Label("KaTeX Live", systemImage: "function")
                        .foregroundStyle(viewModel.mode.brandTint)
                } else if let res = viewModel.compileResult, !res.cancelled {
                    if res.ok {
                        Label(
                            String(format: "Built in %.1fs", Double(res.elapsedMs) / 1000.0),
                            systemImage: "checkmark.circle.fill"
                        )
                        .foregroundStyle(.secondary)
                    } else {
                        let errors = viewModel.errorCount
                        Button {
                            viewModel.isProblemsVisible = true
                        } label: {
                            Label {
                                Text(errors > 0 ? "\(errors) error\(errors == 1 ? "" : "s")" : "Build failed")
                                    .foregroundStyle(.primary)
                                    .fontWeight(.medium)
                            } icon: {
                                Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
                            }
                        }
                        .buttonStyle(.plain)
                        .help("Show Problems (⇧⌘M)")
                    }
                }
            case .mermaid:
                if viewModel.mermaidError != nil {
                    Label {
                        Text("Syntax error")
                            .foregroundStyle(.primary)
                            .fontWeight(.medium)
                    } icon: {
                        Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
                    }
                }
            case .markdown:
                EmptyView()
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .liquidGlassCapsule(
            tint: isErrorState ? .red.opacity(0.22) : nil,
            shadowRadius: 8
        )
    }

    private var isErrorState: Bool {
        if viewModel.mode == .mermaid && viewModel.mermaidError != nil { return true }
        if viewModel.mode == .latex, let res = viewModel.compileResult, !res.cancelled, !res.ok { return true }
        return false
    }

    private var wordsLabel: String {
        let count = viewModel.wordCount
        return "\(count) word\(count == 1 ? "" : "s")"
    }

    private var outcome: String? {
        guard viewModel.mode == .latex, !viewModel.isCompiling, let res = viewModel.compileResult, !res.cancelled else { return nil }
        if res.ok { return "Compiled successfully" }
        let e = viewModel.errorCount
        return e > 0 ? "\(e) error\(e == 1 ? "" : "s")" : "Build failed"
    }
}
