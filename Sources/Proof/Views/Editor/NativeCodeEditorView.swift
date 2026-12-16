import AppKit
import ProofCore
import SwiftUI

public struct NativeCodeEditorView: NSViewRepresentable {
    public let mode: WorkspaceMode
    public let fileKey: String?
    public let text: String
    public let revealRequest: (id: UUID, line: Int)?
    public let cursorRestoreRequest: (id: UUID, line: Int, col: Int)?
    public let formatRequest: (id: UUID, kind: WorkspaceViewModel.FormatKind)?
    public let editRequest: (id: UUID, range: NSRange, replacement: String)?
    public let onTextChange: (String) -> Void
    public let onCursorChange: (Int, Int) -> Void
    public let onTopLineChange: (Int) -> Void
    public let fontSize: CGFloat
    public let showLineNumbers: Bool
    public let wrapLines: Bool
    public let diagnostics: [TexDiagnostic]

    public init(
        mode: WorkspaceMode,
        fileKey: String?,
        text: String,
        revealRequest: (id: UUID, line: Int)?,
        cursorRestoreRequest: (id: UUID, line: Int, col: Int)? = nil,
        formatRequest: (id: UUID, kind: WorkspaceViewModel.FormatKind)?,
        editRequest: (id: UUID, range: NSRange, replacement: String)? = nil,
        diagnostics: [TexDiagnostic] = [],
        onTextChange: @escaping (String) -> Void,
        onCursorChange: @escaping (Int, Int) -> Void,
        onTopLineChange: @escaping (Int) -> Void,
        fontSize: CGFloat = 13,
        showLineNumbers: Bool = true,
        wrapLines: Bool = true
    ) {
        self.fontSize = fontSize
        self.showLineNumbers = showLineNumbers
        self.wrapLines = wrapLines
        self.mode = mode
        self.fileKey = fileKey
        self.text = text
        self.revealRequest = revealRequest
        self.cursorRestoreRequest = cursorRestoreRequest
        self.formatRequest = formatRequest
        self.editRequest = editRequest
        self.diagnostics = diagnostics
        self.onTextChange = onTextChange
        self.onCursorChange = onCursorChange
        self.onTopLineChange = onTopLineChange
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    static func applyWrap(_ wrap: Bool, scrollView: NSScrollView, textView: ProofTextView) {
        guard let tc = textView.textContainer else { return }
        scrollView.hasHorizontalScroller = !wrap
        textView.isHorizontallyResizable = !wrap
        tc.widthTracksTextView = wrap
        textView.autoresizingMask = wrap ? [.width] : []
        if wrap {
            let w = scrollView.contentSize.width
            tc.containerSize = NSSize(width: w, height: CGFloat.greatestFiniteMagnitude)
            textView.setFrameSize(NSSize(width: w, height: textView.frame.height))
        } else {
            tc.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        }
    }

    static func typingAttributes(fontSize: CGFloat) -> [NSAttributedString.Key: Any] {
        [
            .font: NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: SyntaxHighlighter.paragraphStyle()
        ]
    }

    public func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor
        scrollView.usesPredominantAxisScrolling = false
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: 56, right: 0)

        let contentSize = scrollView.contentSize
        let textStorage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        layoutManager.allowsNonContiguousLayout = true
        textStorage.addLayoutManager(layoutManager)

        let textContainer = NSTextContainer(containerSize: NSSize(width: contentSize.width, height: CGFloat.greatestFiniteMagnitude))
        layoutManager.addTextContainer(textContainer)

        let textView = ProofTextView(frame: NSRect(origin: .zero, size: contentSize), textContainer: textContainer)
        textView.minSize = NSSize(width: 0, height: contentSize.height)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.isAutomaticTextCompletionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        textView.textColor = .labelColor
        textView.backgroundColor = .textBackgroundColor
        textView.insertionPointColor = .controlAccentColor
        textView.textContainerInset = NSSize(width: 20, height: 22)
        textView.delegate = context.coordinator
        textView.mode = mode
        textStorage.delegate = textView
        textView.defaultParagraphStyle = SyntaxHighlighter.paragraphStyle()
        textView.typingAttributes = Self.typingAttributes(fontSize: fontSize)
        textView.setAccessibilityLabel("Source editor")

        scrollView.documentView = textView
        Self.applyWrap(wrapLines, scrollView: scrollView, textView: textView)

        let ruler = LineNumberRulerView(textView: textView)
        scrollView.verticalRulerView = ruler
        scrollView.hasVerticalRuler = true
        scrollView.rulersVisible = showLineNumbers

        let c = context.coordinator
        c.textView = textView
        c.rulerView = ruler
        c.appliedFontSize = fontSize
        c.appliedWrap = wrapLines
        c.appliedMode = mode
        c.setupNotifications(scrollView: scrollView, textView: textView)
        textView.onAppearanceChange = { [weak c] in c?.fullHighlight() }

        c.isProgrammaticChange = true
        textView.string = text
        textView.invalidateLineIndex()
        c.loadedFileKey = fileKey
        c.lastSeenText = text
        c.isProgrammaticChange = false
        c.fullHighlight()
        c.applyDiagnostics(diagnostics)
        ruler.updateThicknessIfNeeded()
        ruler.needsDisplay = true

        return scrollView
    }

    public func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let c = context.coordinator
        c.parent = self
        guard let textView = c.textView else { return }

        var needsFullHighlight = false
        textView.mode = mode
        if c.appliedMode != mode {
            c.appliedMode = mode
            needsFullHighlight = true
        }
        if c.appliedFontSize != fontSize {
            c.appliedFontSize = fontSize
            textView.font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
            textView.typingAttributes = Self.typingAttributes(fontSize: fontSize)
            needsFullHighlight = true
            c.rulerView?.updateThicknessIfNeeded()
        }
        if c.appliedWrap != wrapLines {
            c.appliedWrap = wrapLines
            Self.applyWrap(wrapLines, scrollView: scrollView, textView: textView)
        }
        if scrollView.rulersVisible != showLineNumbers {
            scrollView.rulersVisible = showLineNumbers
        }

        let fileChanged = c.loadedFileKey != fileKey
        let textChanged = text != c.lastSeenText
        c.lastSeenText = text
        if fileChanged || (textChanged && !c.isEditing && textView.string != text) {
            c.isProgrammaticChange = true
            let oldRanges = textView.selectedRanges
            // Drop old file's diagnostic ranges before fullHighlight so they never paint onto the new file.
            if fileChanged {
                c.clearTrackedDiagnostics()
            }
            textView.string = text
            textView.invalidateLineIndex()
            needsFullHighlight = true
            let length = (text as NSString).length
            if !fileChanged {
                let clamped = oldRanges.map { v -> NSValue in
                    let r = v.rangeValue
                    let loc = min(r.location == NSNotFound ? 0 : r.location, length)
                    return NSValue(range: NSRange(location: loc, length: min(r.length, length - loc)))
                }
                textView.selectedRanges = clamped.isEmpty ? [NSValue(range: NSRange(location: 0, length: 0))] : clamped
            } else {
                textView.undoManager?.removeAllActions()
                textView.setSelectedRange(NSRange(location: 0, length: 0))
            }
            c.loadedFileKey = fileKey
            c.isProgrammaticChange = false
            c.rulerView?.updateThicknessIfNeeded()
            c.rulerView?.needsDisplay = true
        }

        if needsFullHighlight { c.fullHighlight() }
        if fileChanged || c.appliedDiagnostics != diagnostics {
            c.applyDiagnostics(diagnostics)
            c.rulerView?.needsDisplay = true
        }

        if let req = cursorRestoreRequest, req.id != c.lastCursorRestoreID {
            c.lastCursorRestoreID = req.id
            c.restoreCursor(line: req.line, col: req.col)
        }

        if let req = revealRequest, req.id != c.lastRevealID {
            c.lastRevealID = req.id
            c.revealLine(req.line)
        }

        if let req = editRequest, req.id != c.lastEditID {
            c.lastEditID = req.id
            let length = (textView.string as NSString).length
            if req.range.location != NSNotFound, NSMaxRange(req.range) <= length,
               textView.shouldChangeText(in: req.range, replacementString: req.replacement) {
                let selection = textView.selectedRanges
                textView.insertText(req.replacement, replacementRange: req.range)
                textView.selectedRanges = selection
            }
        }

        if let fmt = formatRequest, fmt.id != c.lastFormatID {
            c.lastFormatID = fmt.id
            textView.applyFormatting(fmt.kind)
        }
    }

    // MARK: - Coordinator

    @MainActor
    public final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: NativeCodeEditorView
        weak var textView: ProofTextView?
        weak var rulerView: LineNumberRulerView?
        var loadedFileKey: String?
        var lastSeenText: String?
        var isEditing = false
        var isProgrammaticChange = false
        var lastRevealID: UUID?
        var lastCursorRestoreID: UUID?
        var lastFormatID: UUID?
        var lastEditID: UUID?
        var appliedFontSize: CGFloat = 13
        var appliedWrap = true
        var appliedMode: WorkspaceMode?
        var appliedDiagnostics: [TexDiagnostic] = []
        private var trackedDiagnostics: [EditorTextOps.TrackedDiagnostic] = []
        private var blocks: [NSRange] = []
        private var lastTextLength = 0
        private var observers: [NSObjectProtocol] = []

        init(parent: NativeCodeEditorView) {
            self.parent = parent
        }

        deinit {
            for obs in observers {
                NotificationCenter.default.removeObserver(obs)
            }
        }

        func setupNotifications(scrollView: NSScrollView, textView: ProofTextView) {
            scrollView.contentView.postsBoundsChangedNotifications = true
            let boundsObs = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification,
                object: scrollView.contentView,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.rulerView?.needsDisplay = true
                    self?.reportTopLine()
                }
            }
            observers = [boundsObs]
        }

        func fullHighlight() {
            guard let ts = textView?.textStorage else { return }
            let mode = parent.mode
            blocks = SyntaxHighlighter.blocks(in: ts.string as NSString, mode: mode)
            lastTextLength = ts.length
            SyntaxHighlighter.highlight(textStorage: ts, mode: mode, fontSize: parent.fontSize, range: nil, blocks: blocks)
            applyDiagnosticAttributes(limitedTo: nil)
        }

        /// Re-highlights only the edited paragraph (plus any enclosing code block);
        /// falls back to a full pass when a fence/verbatim delimiter is involved.
        private func highlightEdited(_ edited: NSRange, delta: Int) {
            guard let ts = textView?.textStorage else { return }
            let len = ts.length
            guard len > 0 else { return }
            guard edited.location != NSNotFound, edited.location <= len else { return fullHighlight() }

            // Shift tracked diagnostics so underlines & gutter dots track edits instead of drifting.
            if !trackedDiagnostics.isEmpty {
                removeDiagnosticAttributes()
                trackedDiagnostics = EditorTextOps.shiftDiagnostics(
                    trackedDiagnostics,
                    editedRange: edited,
                    delta: delta,
                    newLength: len
                )
                refreshRulerDiagnosticLines()
            }

            let mode = parent.mode
            let ns = ts.string as NSString
            var range = ns.paragraphRange(for: NSRange(location: edited.location, length: min(edited.length, len - edited.location)))
            if mode != .mermaid {
                if SyntaxHighlighter.containsDelimiter(ns.substring(with: range), mode: mode) {
                    return fullHighlight()
                }
                let oldEnd = edited.location + edited.length - delta
                let oldRange = NSRange(location: edited.location, length: max(0, oldEnd - edited.location))
                if blocks.contains(where: { NSIntersectionRange($0, oldRange).length > 0 }) {
                    return fullHighlight()
                }
                if delta != 0 {
                    blocks = blocks.map { block in
                        block.location >= oldEnd
                            ? NSRange(location: block.location + delta, length: block.length)
                            : block
                    }
                }
                for b in blocks where b.location <= NSMaxRange(range) && NSMaxRange(b) >= range.location {
                    range = NSUnionRange(range, b)
                }
            }
            SyntaxHighlighter.highlight(textStorage: ts, mode: mode, fontSize: parent.fontSize, range: range, blocks: blocks)
            applyDiagnosticAttributes(limitedTo: nil)
        }

        public func textDidChange(_ notification: Notification) {
            guard !isProgrammaticChange, let textView else { return }
            isEditing = true
            parent.onTextChange(textView.string)
            isEditing = false

            let length = textView.textStorage?.length ?? 0
            let delta = length - lastTextLength
            lastTextLength = length
            highlightEdited(textView.textStorage?.editedRange ?? NSRange(location: NSNotFound, length: 0), delta: delta)
            rulerView?.updateThicknessIfNeeded()
            rulerView?.needsDisplay = true
            textView.needsDisplay = true
        }

        // MARK: Diagnostics

        func clearTrackedDiagnostics() {
            trackedDiagnostics = []
            rulerView?.diagnosticLines = [:]
        }

        /// Errors get a red wash and an underline; warnings get amber. Both also
        /// appear as dots in the gutter, so a problem is visible without opening the panel.
        func applyDiagnostics(_ diagnostics: [TexDiagnostic]) {
            appliedDiagnostics = diagnostics
            removeDiagnosticAttributes()
            trackedDiagnostics = []
            guard let textView, let file = parent.fileKey else {
                rulerView?.diagnosticLines = [:]
                return
            }
            let target = URL(fileURLWithPath: file).standardizedFileURL.path
            var items: [EditorTextOps.TrackedDiagnostic] = []
            for diag in diagnostics {
                let diagPath = diag.file.isEmpty ? target : URL(fileURLWithPath: diag.file).standardizedFileURL.path
                guard diagPath == target else { continue }
                let line = max(1, diag.line)
                let range = textView.contentRange(forLine: line)
                if range.length > 0 {
                    items.append(EditorTextOps.TrackedDiagnostic(range: range, isWarning: diag.isWarning))
                } else {
                    // Empty line still gets a gutter dot via a 0-length anchor.
                    items.append(EditorTextOps.TrackedDiagnostic(range: range, isWarning: diag.isWarning))
                }
            }
            trackedDiagnostics = items
            refreshRulerDiagnosticLines()
            applyDiagnosticAttributes(limitedTo: nil)
        }

        private func refreshRulerDiagnosticLines() {
            guard let textView else {
                rulerView?.diagnosticLines = [:]
                return
            }
            var marks: [Int: Bool] = [:]
            for item in trackedDiagnostics {
                let line = textView.lineNumber(forCharacterIndex: item.range.location)
                marks[line] = marks[line] == true || !item.isWarning
            }
            rulerView?.diagnosticLines = marks
        }

        private func removeDiagnosticAttributes() {
            guard let storage = textView?.textStorage, !trackedDiagnostics.isEmpty else { return }
            let full = NSRange(location: 0, length: storage.length)
            storage.beginEditing()
            for item in trackedDiagnostics {
                let target = NSIntersectionRange(item.range, full)
                guard target.length > 0 else { continue }
                storage.removeAttribute(.backgroundColor, range: target)
                storage.removeAttribute(.underlineStyle, range: target)
                storage.removeAttribute(.underlineColor, range: target)
            }
            storage.endEditing()
        }

        private func applyDiagnosticAttributes(limitedTo limit: NSRange?) {
            guard let storage = textView?.textStorage, !trackedDiagnostics.isEmpty else { return }
            let full = NSRange(location: 0, length: storage.length)
            storage.beginEditing()
            for item in trackedDiagnostics {
                let target = NSIntersectionRange(item.range, limit ?? full)
                guard target.length > 0 else { continue }
                let color = item.isWarning ? NSColor.systemYellow : NSColor.systemRed
                storage.addAttributes([
                    .backgroundColor: color.withAlphaComponent(item.isWarning ? 0.07 : 0.09),
                    .underlineStyle: NSUnderlineStyle.single.rawValue,
                    .underlineColor: color.withAlphaComponent(0.85)
                ], range: target)
            }
            storage.endEditing()
        }

        public func textViewDidChangeSelection(_ notification: Notification) {
            guard !isProgrammaticChange, let textView else { return }
            textView.needsDisplay = true
            rulerView?.needsDisplay = true
            let (line, col) = textView.currentLineAndColumn()
            parent.onCursorChange(line, col)
        }

        func reportTopLine() {
            guard let textView,
                  let scrollView = textView.enclosingScrollView,
                  let layoutManager = textView.layoutManager,
                  let textContainer = textView.textContainer,
                  layoutManager.numberOfGlyphs > 0 else { return }
            let visibleRect = scrollView.documentVisibleRect
            let topPoint = NSPoint(
                x: textView.textContainerInset.width,
                y: max(0, visibleRect.minY - textView.textContainerInset.height)
            )
            let glyphIndex = layoutManager.glyphIndex(for: topPoint, in: textContainer)
            let charIndex = layoutManager.characterIndexForGlyph(at: glyphIndex)
            parent.onTopLineChange(textView.lineNumber(forCharacterIndex: charIndex))
        }

        func restoreCursor(line: Int, col: Int) {
            guard let textView else { return }
            let offset = textView.offset(line: line, col: col)
            let range = NSRange(location: offset, length: 0)
            textView.setSelectedRange(range)
            textView.scrollRangeToVisible(range)
            rulerView?.needsDisplay = true
        }

        func revealLine(_ targetLine: Int) {
            guard let textView else { return }
            let range = textView.contentRange(forLine: targetLine)
            textView.window?.makeFirstResponder(textView)
            textView.setSelectedRange(NSRange(location: range.location, length: 0))
            textView.scrollRangeToVisible(range)
            if range.length > 0 {
                textView.showFindIndicator(for: range)
            }
        }
    }
}
