import AppKit
import ProofCore

public final class LineNumberRulerView: NSRulerView {
    private weak var textView: ProofTextView?
    /// Line number -> true when the line has at least one error, false for warnings only.
    var diagnosticLines: [Int: Bool] = [:]

    init(textView: ProofTextView) {
        self.textView = textView
        super.init(scrollView: textView.enclosingScrollView, orientation: .verticalRuler)
        self.clientView = textView
        self.ruleThickness = 44
        setAccessibilityElement(false)
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    /// Expands the gutter to fit large line numbers (10,000+) and larger editor font sizes.
    func updateThicknessIfNeeded() {
        guard let textView else { return }
        let digits = max(3, String(textView.lineCount()).count)
        let numSize = max(9, (textView.font?.pointSize ?? 13) - 2)
        let font = NSFont.monospacedDigitSystemFont(ofSize: numSize, weight: .semibold)
        let sample = String(repeating: "8", count: digits) as NSString
        let textWidth = ceil(sample.size(withAttributes: [.font: font]).width)
        // Left dot area (16 pt) + digits + right padding (10 pt).
        let target = max(44, textWidth + 26)
        if abs(ruleThickness - target) >= 1 {
            ruleThickness = target
        }
    }

    public override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let textView = self.textView,
              let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer else { return }

        NSColor.textBackgroundColor.setFill()
        bounds.fill()

        let visibleRect = textView.visibleRect
        let starts = textView.lineStartOffsets()
        let length = textView.textStorage?.length ?? 0
        let activeLine = textView.currentLineAndColumn().0
        let numSize = max(9, (textView.font?.pointSize ?? 13) - 2)

        let defaultAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: numSize, weight: .regular),
            .foregroundColor: NSColor.secondaryLabelColor.withAlphaComponent(0.45)
        ]
        let activeAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: numSize, weight: .semibold),
            .foregroundColor: NSColor.labelColor
        ]

        let glyphCount = layoutManager.numberOfGlyphs
        let visibleGlyphs = layoutManager.glyphRange(forBoundingRect: visibleRect, in: textContainer)
        var firstChar = 0, lastChar = 0
        if visibleGlyphs.length > 0, glyphCount > 0 {
            firstChar = layoutManager.characterIndexForGlyph(at: min(visibleGlyphs.location, glyphCount - 1))
            lastChar = layoutManager.characterIndexForGlyph(at: min(NSMaxRange(visibleGlyphs), glyphCount) - 1)
        }
        let reachesEnd = visibleGlyphs.length == 0 || NSMaxRange(visibleGlyphs) >= glyphCount

        var i = LineIndex.lineIndex(of: firstChar, in: starts)
        while i < starts.count {
            let start = starts[i]
            let atEnd = start >= length
            if start > lastChar && !(atEnd && reachesEnd) { break }

            var lineRect: NSRect
            if atEnd || glyphCount == 0 {
                lineRect = layoutManager.extraLineFragmentRect
                if lineRect.isEmpty { lineRect = NSRect(x: 0, y: 0, width: 0, height: 18) }
            } else {
                let gi = min(layoutManager.glyphIndexForCharacter(at: start), glyphCount - 1)
                lineRect = layoutManager.lineFragmentRect(forGlyphAt: gi, effectiveRange: nil)
            }
            let y = lineRect.minY + textView.textContainerInset.height - visibleRect.minY
            if y > bounds.height { break }

            let textFont = textView.font ?? NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
            let fontHeight = ceil(textFont.ascender - textFont.descender + textFont.leading)
            let label = "\(i + 1)" as NSString
            let attrs = (i + 1 == activeLine) ? activeAttrs : defaultAttrs
            let size = label.size(withAttributes: attrs)
            label.draw(at: NSPoint(x: ruleThickness - size.width - 10, y: y + (fontHeight - size.height) * 0.5), withAttributes: attrs)
            if let isError = diagnosticLines[i + 1] {
                (isError ? NSColor.systemRed : NSColor.systemYellow).setFill()
                let dot = NSBezierPath(ovalIn: NSRect(x: 6, y: y + (fontHeight - 6) * 0.5, width: 6, height: 6))
                dot.fill()
            }
            i += 1
        }
    }
}
