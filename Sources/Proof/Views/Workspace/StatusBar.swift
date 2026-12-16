import ProofCore
import SwiftUI

/// Context-aware floating Liquid Glass status HUD.
/// - In Preview-Only mode: hides editor cursor/word clutter so the document owns the screen
///   (only showing transient toasts, active compiling state, or clickable build errors).
/// - In Editor / Split mode: sits cleanly at bottom-leading under the editor, leaving
///   bottom-trailing clear for the PDF page navigator — never stacked, never colliding.
struct StatusBar: View {
    var viewModel: WorkspaceViewModel

    private var showsEditorMetrics: Bool {
        viewModel.hasActiveDocument && viewModel.layout != .preview
    }

    private var hasActiveStatus: Bool {
        if viewModel.statusMessage != nil { return true }
        switch viewModel.mode {
        case .latex:
            if viewModel.isCompiling { return true }
            if let res = viewModel.compileResult, !res.cancelled, !res.ok { return true }
            return false
        case .mermaid:
            return viewModel.mermaidError != nil
        case .markdown:
            return false
        }
    }

    var body: some View {
        if showsEditorMetrics || hasActiveStatus {
            GlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    if showsEditorMetrics {
                        editorMetricsPill
                    }

                    if hasActiveStatus {
                        statusPill
                            .transition(.opacity.combined(with: .scale(scale: 0.95)))
                    }

                    Spacer(minLength: 0)
                        .allowsHitTesting(false)
                }
            }
            .animation(.spring(response: 0.24, dampingFraction: 0.86), value: viewModel.statusMessage)
            .animation(.spring(response: 0.24, dampingFraction: 0.86), value: viewModel.layout)
            .onChange(of: outcome) { _, new in
                if let new { AccessibilityNotification.Announcement(new).post() }
            }
        }
    }

    private var editorMetricsPill: some View {
        HStack(spacing: 7) {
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

            if viewModel.mode == .latex, !viewModel.isSnippetMode, !viewModel.isScratchpad, let root = viewModel.rootTexPath {
                dotSeparator
                Button {
                    viewModel.revealMainFile()
                } label: {
                    Label((root as NSString).lastPathComponent, systemImage: "scope")
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
                .help("Open main file — \(viewModel.relativePath(root))")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, 12)
        .padding(.vertical, 5.5)
        .liquidGlassCapsule(shadowRadius: 8)
    }

    @ViewBuilder
    private var statusPill: some View {
        if viewModel.mode == .latex, viewModel.isCompiling {
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text("Compiling…")
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 11)
            .padding(.vertical, 5.5)
            .liquidGlassCapsule(shadowRadius: 8)
            .accessibilityElement(children: .combine)
        } else if viewModel.mode == .latex, let res = viewModel.compileResult, !res.cancelled, !res.ok {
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
            .font(.caption)
            .padding(.horizontal, 11)
            .padding(.vertical, 5.5)
            .liquidGlassCapsule(tint: .red.opacity(0.24), shadowRadius: 8)
            .help("Show Problems (⇧⌘M)")
        } else if viewModel.mode == .mermaid, viewModel.mermaidError != nil {
            Label {
                Text("Syntax error")
                    .foregroundStyle(.primary)
                    .fontWeight(.medium)
            } icon: {
                Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
            }
            .font(.caption)
            .padding(.horizontal, 11)
            .padding(.vertical, 5.5)
            .liquidGlassCapsule(tint: .red.opacity(0.24), shadowRadius: 8)
        } else if let message = viewModel.statusMessage {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(viewModel.mode.brandTint)
                Text(message)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .font(.caption.weight(.medium))
            .padding(.horizontal, 11)
            .padding(.vertical, 5.5)
            .frame(maxWidth: 280, alignment: .leading)
            .liquidGlassCapsule(shadowRadius: 8)
        }
    }

    private var dotSeparator: some View {
        Text("·")
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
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
