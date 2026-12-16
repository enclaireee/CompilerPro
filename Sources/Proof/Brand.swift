import ProofCore
import SwiftUI

/// Brand tokens for Proof — Liquid Glass studio with crisp mode accents.
enum Brand {
    static let name = "Proof"
    static let tagline = "Source in. Page out."
    static let subtitle = "LaTeX, Mermaid and Markdown — live preview, fully offline."

    static let obsidian = Color(red: 0.06, green: 0.07, blue: 0.09)
    static let accent = Color.accentColor
}

extension WorkspaceMode {
    /// Optical tint used for mode badges, active glass pills, and selection highlights.
    var brandTint: Color {
        switch self {
        case .latex: Color(red: 0.18, green: 0.48, blue: 0.96)
        case .mermaid: Color(red: 0.86, green: 0.24, blue: 0.54)
        case .markdown: Color(red: 0.38, green: 0.38, blue: 0.92)
        }
    }

    var shortLabel: String {
        switch self {
        case .latex: "LaTeX"
        case .mermaid: "Mermaid"
        case .markdown: "Markdown"
        }
    }

    var defaultFileName: String {
        switch self {
        case .latex: "Untitled.tex"
        case .mermaid: "Untitled.mmd"
        case .markdown: "Untitled.md"
        }
    }

    /// Richer, immediately-previewable starter content for instant scratchpad entry.
    var scratchpadStarter: String {
        switch self {
        case .latex:
            return """
            \\documentclass[11pt]{article}
            \\usepackage{amsmath, amssymb}
            \\usepackage[margin=1in]{geometry}

            \\title{Untitled Proof}
            \\author{}
            \\date{\\today}

            \\begin{document}
            \\maketitle

            \\section{Introduction}
            Start typing your LaTeX here, or press \\texttt{\\string\\textbf} and compile with \\texttt{Cmd+Return}.

            \\[
              e^{i\\pi} + 1 = 0
            \\]

            \\end{document}
            """
        case .mermaid:
            return """
            flowchart LR
              A[Source] --> B{Proof}
              B --> C[Live Preview]
              B --> D[Export SVG / PNG]
            """
        case .markdown:
            return """
            # Untitled Note

            Write **Markdown**, inline math like $E = mc^2$, or Mermaid diagrams — all previewed live and offline.

            $$
            \\int_0^\\infty e^{-x^2}\\,dx = \\frac{\\sqrt{\\pi}}{2}
            $$

            - [x] Instant scratchpad — no folder required
            - [ ] Press `⌘S` whenever you're ready to save
            """
        }
    }

    /// Refined gradient for mode icon badges.
    var brandGradient: LinearGradient {
        switch self {
        case .latex:
            LinearGradient(
                colors: [Color(red: 0.20, green: 0.50, blue: 0.98), Color(red: 0.11, green: 0.34, blue: 0.82)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .mermaid:
            LinearGradient(
                colors: [Color(red: 0.90, green: 0.27, blue: 0.57), Color(red: 0.70, green: 0.18, blue: 0.62)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .markdown:
            LinearGradient(
                colors: [Color(red: 0.41, green: 0.41, blue: 0.95), Color(red: 0.28, green: 0.26, blue: 0.78)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }
}
