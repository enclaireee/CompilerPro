import AppKit
import ProofCore

enum SyntaxHighlighter {
    private static func dyn(_ light: (CGFloat, CGFloat, CGFloat), _ dark: (CGFloat, CGFloat, CGFloat)) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let c = isDark ? dark : light
            return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)
        }
    }

    // Dynamic colors: resolved against the view's appearance at draw time.
    private static let cmdColor = dyn((0.05, 0.35, 0.75), (0.40, 0.72, 0.98))
    private static let kwColor = dyn((0.61, 0.14, 0.58), (0.98, 0.37, 0.64))
    private static let mathColor = dyn((0.04, 0.46, 0.39), (0.38, 0.85, 0.77))
    private static let strColor = dyn((0.77, 0.10, 0.09), (0.99, 0.42, 0.36))

    private static let texCommandRegex = try! NSRegularExpression(pattern: #"\\[a-zA-Z@]+\*?"#)
    private static let texEnvRegex = try! NSRegularExpression(pattern: #"\\(?:begin|end)\{[^}]*\}"#)
    // Line-local, so multi-line $$...$$ is not colored; needed for paragraph-local re-highlighting.
    private static let texMathRegex = try! NSRegularExpression(pattern: #"\$\$?[^$\n]+\$\$?"#)
    // A % starts a comment iff preceded by an even number of backslashes; group 2 is the comment.
    private static let texCommentRegex = try! NSRegularExpression(pattern: #"(?<!\\)((?:\\\\)*)(%.*$)"#, options: [.anchorsMatchLines])

    private static let mdHeadingRegex = try! NSRegularExpression(pattern: #"^#{1,6}[ \t]+.*$"#, options: [.anchorsMatchLines])
    private static let mdBoldRegex = try! NSRegularExpression(pattern: #"\*\*[^*\n]+\*\*"#)
    private static let mdCodeRegex = try! NSRegularExpression(pattern: #"`[^`\n]+`"#)
    private static let mdLinkRegex = try! NSRegularExpression(pattern: #"\[[^\]\n]+\]\([^)\n]+\)"#)

    private static let mmdKeywordRegex = try! NSRegularExpression(
        pattern: #"\b(graph|flowchart|sequenceDiagram|classDiagram|stateDiagram(?:-v2)?|erDiagram|gantt|pie|journey|gitGraph|mindmap|timeline|subgraph|end|participant|actor|loop|alt|else|opt|par|note|title|section|class|state|direction|style|classDef)\b"#
    )
    private static let mmdArrowRegex = try! NSRegularExpression(pattern: #"-->|==>|-\.->|---"#)
    private static let mmdStringRegex = try! NSRegularExpression(pattern: #""[^"\n]*""#)
    private static let mmdCommentRegex = try! NSRegularExpression(pattern: #"%%.*$"#, options: [.anchorsMatchLines])

    private static let mdFenceRegex = try! NSRegularExpression(pattern: #"^(```|~~~)[^\n]*\n[\s\S]*?^\1[^\n]*$"#, options: [.anchorsMatchLines])
    private static let texVerbatimRegex = try! NSRegularExpression(pattern: #"\\begin\{(verbatim|lstlisting|minted)\*?\}[\s\S]*?\\end\{\1\*?\}"#)

    static let editorLineSpacing: CGFloat = 5

    static func paragraphStyle() -> NSMutableParagraphStyle {
        let p = NSMutableParagraphStyle()
        p.lineHeightMultiple = 1.0
        p.lineSpacing = editorLineSpacing
        return p
    }

    /// Multi-line code regions (Markdown fences, LaTeX verbatim-like environments).
    static func blocks(in string: NSString, mode: WorkspaceMode) -> [NSRange] {
        let full = NSRange(location: 0, length: string.length)
        guard full.length > 0 else { return [] }
        let regex: NSRegularExpression
        switch mode {
        case .markdown: regex = mdFenceRegex
        case .latex: regex = texVerbatimRegex
        case .mermaid: return []
        }
        return regex.matches(in: string as String, range: full).map(\.range)
    }

    static func containsDelimiter(_ text: String, mode: WorkspaceMode) -> Bool {
        switch mode {
        case .markdown: return text.contains("```") || text.contains("~~~")
        case .latex: return text.contains("{verbatim") || text.contains("{lstlisting") || text.contains("{minted")
        case .mermaid: return false
        }
    }

    /// Highlights `range` (or the whole storage when nil). Attribute-only; does not touch undo.
    static func highlight(textStorage: NSTextStorage, mode: WorkspaceMode, fontSize: CGFloat, range: NSRange?, blocks: [NSRange]) {
        let length = textStorage.length
        guard length > 0 else { return }
        let target = NSIntersectionRange(range ?? NSRange(location: 0, length: length), NSRange(location: 0, length: length))
        guard target.length > 0 else { return }

        let baseFont = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        let boldFont = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .bold)
        let paragraphStyle = Self.paragraphStyle()
        let commentColor = NSColor.secondaryLabelColor

        textStorage.beginEditing()
        textStorage.setAttributes([
            .font: baseFont,
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraphStyle
        ], range: target)

        let str = textStorage.string
        switch mode {
        case .latex:
            apply(texCommandRegex, in: str, range: target, to: textStorage, attrs: [.foregroundColor: cmdColor])
            apply(texEnvRegex, in: str, range: target, to: textStorage, attrs: [.foregroundColor: kwColor, .font: boldFont])
            apply(texMathRegex, in: str, range: target, to: textStorage, attrs: [.foregroundColor: mathColor])
            apply(texCommentRegex, in: str, range: target, to: textStorage, attrs: [.foregroundColor: commentColor], group: 2)
        case .markdown:
            apply(mdHeadingRegex, in: str, range: target, to: textStorage, attrs: [.foregroundColor: kwColor, .font: boldFont])
            apply(mdBoldRegex, in: str, range: target, to: textStorage, attrs: [.font: boldFont])
            apply(mdCodeRegex, in: str, range: target, to: textStorage, attrs: [.foregroundColor: mathColor])
            apply(mdLinkRegex, in: str, range: target, to: textStorage, attrs: [.foregroundColor: cmdColor])
            apply(texMathRegex, in: str, range: target, to: textStorage, attrs: [.foregroundColor: mathColor])
        case .mermaid:
            apply(mmdKeywordRegex, in: str, range: target, to: textStorage, attrs: [.foregroundColor: kwColor, .font: boldFont])
            apply(mmdArrowRegex, in: str, range: target, to: textStorage, attrs: [.foregroundColor: cmdColor])
            apply(mmdStringRegex, in: str, range: target, to: textStorage, attrs: [.foregroundColor: strColor])
            apply(mmdCommentRegex, in: str, range: target, to: textStorage, attrs: [.foregroundColor: commentColor])
        }

        for b in blocks {
            let r = NSIntersectionRange(b, target)
            guard r.length > 0 else { continue }
            textStorage.setAttributes([
                .font: baseFont,
                .foregroundColor: mathColor,
                .paragraphStyle: paragraphStyle
            ], range: r)
        }
        textStorage.endEditing()
    }

    private static func apply(
        _ regex: NSRegularExpression,
        in string: String,
        range: NSRange,
        to storage: NSTextStorage,
        attrs: [NSAttributedString.Key: Any],
        group: Int = 0
    ) {
        let limit = storage.length
        regex.enumerateMatches(in: string, range: range) { match, _, _ in
            guard let r = match?.range(at: group), r.location != NSNotFound, NSMaxRange(r) <= limit else { return }
            storage.addAttributes(attrs, range: r)
        }
    }
}
