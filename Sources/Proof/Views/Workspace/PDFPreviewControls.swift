import ProofCore
import SwiftUI

/// Floating Liquid Glass controls over the PDF: Find bar at top-trailing and a single,
/// unobtrusive page navigator capsule (centered in Preview-Only mode, bottom-trailing in Split mode).
struct PDFPreviewControls: View {
    @Bindable var viewModel: WorkspaceViewModel
    @FocusState private var findFocused: Bool
    @State private var pageInput = ""

    private var isPreviewOnly: Bool {
        viewModel.layout == .preview
    }

    var body: some View {
        GlassGroup(spacing: 8) {
            VStack(spacing: 8) {
                HStack {
                    Spacer(minLength: 0)
                    if viewModel.isPDFSearchVisible {
                        findBar
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                Spacer(minLength: 0)
                HStack {
                    if isPreviewOnly { Spacer(minLength: 0) }
                    if !isPreviewOnly { Spacer(minLength: 0) }
                    if viewModel.pdfPageCount > 1 {
                        pageBar
                    }
                    if isPreviewOnly { Spacer(minLength: 0) }
                }
            }
            .padding(.top, 12)
            .padding(.horizontal, 16)
            .padding(.bottom, 14)
        }
        .onChange(of: viewModel.isPDFSearchVisible) { _, visible in
            if visible {
                findFocused = true
                pageInput = "\(viewModel.pdfPage)"
            }
        }
        .onChange(of: viewModel.pdfPage) { _, page in
            pageInput = "\(page)"
        }
        .onAppear { pageInput = "\(viewModel.pdfPage)" }
        .animation(.spring(response: 0.24, dampingFraction: 0.86), value: viewModel.isPDFSearchVisible)
        .animation(.spring(response: 0.26, dampingFraction: 0.86), value: viewModel.layout)
    }

    private var findBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            TextField("Find in PDF", text: $viewModel.pdfSearchQuery)
                .textFieldStyle(.plain)
                .focused($findFocused)
                .frame(width: 170)
                .onSubmit { viewModel.findInPDF(forward: true) }
                .onChange(of: viewModel.pdfSearchQuery) { _, _ in
                    viewModel.resetPDFFindProgress()
                }
            if let total = viewModel.pdfFindTotal {
                if total == 0 {
                    Text("No matches")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("\(viewModel.pdfFindCurrent)/\(total)")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            GlassIconButton(
                systemImage: "chevron.up",
                help: "Previous Match (⌥⇧⌘G)",
                disabled: viewModel.pdfSearchQuery.isEmpty
            ) {
                viewModel.findInPDF(forward: false)
            }

            GlassIconButton(
                systemImage: "chevron.down",
                help: "Next Match (⌥⌘G)",
                disabled: viewModel.pdfSearchQuery.isEmpty
            ) {
                viewModel.findInPDF(forward: true)
            }

            Divider().frame(height: 14)

            Button {
                viewModel.togglePDFSearch()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("Close Find (esc)")
            .keyboardShortcut(.escape, modifiers: [])
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .liquidGlassCapsule(shadowRadius: 12)
        .frame(maxWidth: 420)
        .onAppear { findFocused = true }
    }

    private var pageBar: some View {
        HStack(spacing: 4) {
            GlassIconButton(
                systemImage: "chevron.left",
                help: "Previous Page",
                disabled: viewModel.pdfPage <= 1
            ) {
                viewModel.goToPDFPage(viewModel.pdfPage - 1)
            }

            TextField("", text: $pageInput)
                .textFieldStyle(.plain)
                .multilineTextAlignment(.trailing)
                .frame(width: 28)
                .onSubmit {
                    if let page = Int(pageInput) {
                        let clamped = min(max(1, page), max(1, viewModel.pdfPageCount))
                        pageInput = "\(clamped)"
                        viewModel.goToPDFPage(clamped)
                    } else {
                        pageInput = "\(viewModel.pdfPage)"
                    }
                }

            Text("of \(viewModel.pdfPageCount)")
                .foregroundStyle(.secondary)
                .monospacedDigit()

            GlassIconButton(
                systemImage: "chevron.right",
                help: "Next Page",
                disabled: viewModel.pdfPage >= viewModel.pdfPageCount
            ) {
                viewModel.goToPDFPage(viewModel.pdfPage + 1)
            }
        }
        .font(.caption)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .liquidGlassCapsule(shadowRadius: 8)
    }
}
