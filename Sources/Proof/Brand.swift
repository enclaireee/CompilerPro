import ProofCore
import SwiftUI

/// Minimalist brand tokens for Proof — monochrome obsidian & white with subtle native mode accents.
enum Brand {
    static let name = "Proof"
    static let tagline = "Source in. Page out."
    static let subtitle = "LaTeX, Mermaid and Markdown — live preview, fully offline."

    static let obsidian = Color(red: 0.06, green: 0.07, blue: 0.09)
    static let accent = Color.accentColor
}

extension WorkspaceMode {
    /// Clean mode tint used for selection borders and accents.
    var brandTint: Color {
        switch self {
        case .latex: Color.blue
        case .mermaid: Color.pink
        case .markdown: Color.indigo
        }
    }

    /// Subtle refined gradient for mode badges in Welcome recents and New Project templates.
    var brandGradient: LinearGradient {
        switch self {
        case .latex:
            LinearGradient(
                colors: [Color(red: 0.16, green: 0.45, blue: 0.96), Color(red: 0.10, green: 0.32, blue: 0.80)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .mermaid:
            LinearGradient(
                colors: [Color(red: 0.88, green: 0.25, blue: 0.56), Color(red: 0.68, green: 0.20, blue: 0.68)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .markdown:
            LinearGradient(
                colors: [Color(red: 0.38, green: 0.39, blue: 0.92), Color(red: 0.27, green: 0.25, blue: 0.76)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }
}
