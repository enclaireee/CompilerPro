import AppKit
import ProofCore

public final class ProofTextView: NSTextView, NSTextStorageDelegate {
    public var mode: WorkspaceMode = .latex
    var onAppearanceChange: (() -> Void)?

    private static let pairs: [Character: Character] = [
        "{": "}",
        "[": "]",
        "(": ")",
        "\"": "\""
    ]

    private var lineIndex = LineIndex()

    func invalidateLineIndex() { lineIndex.invalidate() }

    public func textStorage(
        _ textStorage: NSTextStorage,
        didProcessEditing editedMask: NSTextStorageEditActions,
        range editedRange: NSRange,
        changeInLength delta: Int
    ) {
        guard editedMask.contains(.editedCharacters) else { return }
        lineIndex.applyEdit(editedRange: editedRange, delta: delta, newText: textStorage.mutableString)
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        onAppearanceChange?()
        needsDisplay = true
        enclosingScrollView?.verticalRulerView?.needsDisplay = true
    }

    private func ensureLineIndex() -> LineIndex {
        let length = textStorage?.length ?? 0
        if lineIndex.isDirty || lineIndex.length != length {
            lineIndex.rebuild(from: string)
        }
        return lineIndex
    }

    func lineStartOffsets() -> [Int] {
        ensureLineIndex().starts
    }

    func lineCount() -> Int {
        ensureLineIndex().lineCount
    }

    func contentRange(forLine line: Int) -> NSRange {
        ensureLineIndex().contentRange(forLine: line)
    }

    func offset(line: Int, col: Int) -> Int {
        ensureLineIndex().offset(line: line, col: col)
    }

    func currentLineAndColumn() -> (Int, Int) {
        let idx = ensureLineIndex()
        let pair = idx.lineAndColumn(at: selectedRange().location)
        return (pair.line, pair.col)
    }

    func lineNumber(forCharacterIndex charIndex: Int) -> Int {
        ensureLineIndex().lineIndex(of: charIndex) + 1
    }

    public override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard let layoutManager = self.layoutManager,
              let textContainer = self.textContainer else { return }

        guard let nsStr = self.textStorage?.mutableString else { return }
        let loc = selectedRange().location
        guard loc != NSNotFound, loc <= nsStr.length else { return }

        let font = self.font ?? NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        let fontHeight = ceil(font.ascender - font.descender + font.leading)
        let spacing = SyntaxHighlighter.editorLineSpacing
        let pad = spacing * 0.5

        var lineRect: NSRect
        if loc >= nsStr.length, !layoutManager.extraLineFragmentRect.isEmpty {
            lineRect = layoutManager.extraLineFragmentRect
            lineRect.size.height = fontHeight
        } else {
            let lineCharRange = nsStr.lineRange(for: NSRange(location: loc, length: 0))
            let glyphRange = layoutManager.glyphRange(forCharacterRange: lineCharRange, actualCharacterRange: nil)
            if glyphRange.length > 0 {
                lineRect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
                // Remove trailing paragraph lineSpacing so we can distribute padding evenly top & bottom.
                let isLastLine = NSMaxRange(lineCharRange) >= nsStr.length && !nsStr.substring(with: lineCharRange).hasSuffix("\n")
                if !isLastLine && lineRect.height > fontHeight + 0.5 {
                    lineRect.size.height -= spacing
                }
            } else {
                lineRect = NSRect(x: 0, y: 0, width: bounds.width, height: fontHeight)
            }
        }
        if lineRect.height <= 0 {
            lineRect.size.height = fontHeight
        }
        lineRect.origin.y += self.textContainerInset.height - pad
        lineRect.size.height += pad * 2
        lineRect.origin.x = 0
        lineRect.size.width = self.bounds.width

        NSColor.labelColor.withAlphaComponent(0.045).setFill()
        lineRect.fill()
    }

    private func validSelection() -> NSRange? {
        let sel = selectedRange()
        let len = textStorage?.length ?? 0
        guard sel.location != NSNotFound, sel.location + sel.length <= len else { return nil }
        return sel
    }

    private func applyTextEdit(_ edit: EditorTextOps.TextEdit) {
        if shouldChangeText(in: edit.replaceRange, replacementString: edit.replacement) {
            textStorage?.replaceCharacters(in: edit.replaceRange, with: edit.replacement)
            didChangeText()
            setSelectedRange(edit.newSelection)
        }
    }

    public override func insertNewline(_ sender: Any?) {
        guard let sel = validSelection() else {
            super.insertNewline(sender)
            return
        }
        let indent = EditorTextOps.autoIndentPrefix(in: string, at: sel.location)
        let insertion = "\n" + indent
        if shouldChangeText(in: sel, replacementString: insertion) {
            textStorage?.replaceCharacters(in: sel, with: insertion)
            didChangeText()
            setSelectedRange(NSRange(location: sel.location + (insertion as NSString).length, length: 0))
        }
    }

    public override func insertTab(_ sender: Any?) {
        guard let sel = validSelection() else {
            super.insertTab(sender)
            return
        }
        if sel.length > 0,
           let edit = EditorTextOps.indentLines(in: string, selection: sel, outdent: false) {
            applyTextEdit(edit)
            return
        }
        insertText("  ", replacementRange: sel)
    }

    public override func insertBacktab(_ sender: Any?) {
        guard let sel = validSelection(),
              let edit = EditorTextOps.indentLines(in: string, selection: sel, outdent: true) else {
            return
        }
        applyTextEdit(edit)
    }

    public override func insertText(_ string: Any, replacementRange: NSRange) {
        if let str = string as? String, str.count == 1, let ch = str.first,
           let closing = Self.pairs[ch],
           let sel = validSelection(), sel.length > 0, let ts = textStorage {
            let wrapped = "\(ch)\((self.string as NSString).substring(with: sel))\(closing)"
            if shouldChangeText(in: sel, replacementString: wrapped) {
                ts.replaceCharacters(in: sel, with: wrapped)
                didChangeText()
                setSelectedRange(NSRange(location: sel.location + 1, length: sel.length))
                return
            }
        }
        super.insertText(string, replacementRange: replacementRange)
    }

    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == [.command], let chars = event.charactersIgnoringModifiers?.lowercased() {
            switch chars {
            case "b":
                applyFormatting(.bold)
                return true
            case "i":
                applyFormatting(.italic)
                return true
            case "/":
                applyFormatting(.toggleComment)
                return true
            default:
                break
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    public func applyFormatting(_ kind: WorkspaceViewModel.FormatKind) {
        switch kind {
        case .bold:
            if mode == .latex { wrapSelection(prefix: "\\textbf{", suffix: "}") }
            else if mode == .markdown { wrapSelection(prefix: "**", suffix: "**") }
        case .italic:
            if mode == .latex { wrapSelection(prefix: "\\textit{", suffix: "}") }
            else if mode == .markdown { wrapSelection(prefix: "*", suffix: "*") }
        case .toggleComment:
            guard let sel = validSelection(),
                  let edit = EditorTextOps.toggleLineComment(in: string, selection: sel, mode: mode) else { return }
            applyTextEdit(edit)
        }
    }

    private func wrapSelection(prefix: String, suffix: String) {
        guard let sel = validSelection() else { return }
        let inner = (string as NSString).substring(with: sel)
        let replacement = "\(prefix)\(inner)\(suffix)"
        if shouldChangeText(in: sel, replacementString: replacement) {
            textStorage?.replaceCharacters(in: sel, with: replacement)
            didChangeText()
            setSelectedRange(NSRange(location: sel.location + (prefix as NSString).length, length: sel.length))
        }
    }
}
