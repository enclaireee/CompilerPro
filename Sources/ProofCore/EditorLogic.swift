import Foundation

/// UTF-16 line-start offset table (`\n`-separated) with incremental edit updates
/// and O(log n) offset-to-line lookup.
public struct LineIndex: Equatable, Sendable {
    public private(set) var starts: [Int] = [0]
    public private(set) var length: Int = 0
    public private(set) var isDirty: Bool = true

    public init() {}

    public mutating func invalidate() {
        isDirty = true
    }

    public mutating func rebuild(from string: String) {
        let utf16 = string.utf16
        var newStarts = [0]
        var i = 0
        for u in utf16 {
            i += 1
            if u == 10 { newStarts.append(i) }
        }
        starts = newStarts
        length = i
        isDirty = false
    }

    /// Incrementally updates cached line starts after an edit in `text`.
    /// Falls back to marking dirty if length bookkeeping does not match.
    public mutating func applyEdit(editedRange: NSRange, delta: Int, newText: NSString) {
        guard !isDirty, length + delta == newText.length else {
            isDirty = true
            return
        }
        let newLocation = editedRange.location
        let newEnd = editedRange.location + editedRange.length
        let oldEnd = newEnd - delta
        guard newLocation >= 0, newLocation <= length, oldEnd >= 0, oldEnd <= length else {
            isDirty = true
            return
        }

        let lineIdx = Self.lineIndex(of: newLocation, in: starts)
        let lineStart = starts[lineIdx]

        var endIdx = lineIdx + 1
        while endIdx < starts.count && starts[endIdx] <= oldEnd { endIdx += 1 }

        var rebuilt: [Int] = []
        if newEnd > lineStart, newEnd <= newText.length {
            let limit = min(newEnd, newText.length)
            var i = lineStart
            while i < limit {
                if newText.character(at: i) == 10 { rebuilt.append(i + 1) }
                i += 1
            }
        }

        var tail = Array(starts[endIdx...])
        if delta != 0 {
            for i in tail.indices { tail[i] += delta }
        }
        starts = Array(starts[0...lineIdx]) + rebuilt + tail
        length = newText.length
    }

    public var lineCount: Int { max(1, starts.count) }

    /// Zero-based line index containing UTF-16 `offset`.
    public static func lineIndex(of offset: Int, in starts: [Int]) -> Int {
        guard !starts.isEmpty else { return 0 }
        var lo = 0, hi = starts.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if starts[mid] <= offset { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    public func lineIndex(of offset: Int) -> Int {
        Self.lineIndex(of: max(0, offset), in: starts)
    }

    /// 1-based `(line, column)` for a UTF-16 offset.
    public func lineAndColumn(at offset: Int) -> (line: Int, col: Int) {
        let clamped = max(0, min(offset, length))
        let idx = Self.lineIndex(of: clamped, in: starts)
        return (idx + 1, clamped - starts[idx] + 1)
    }

    /// UTF-16 range of a 1-based line's content (excluding trailing `\n`).
    public func contentRange(forLine line: Int) -> NSRange {
        let idx = max(0, min(line - 1, starts.count - 1))
        let start = min(starts[idx], length)
        let end = idx + 1 < starts.count ? max(start, starts[idx + 1] - 1) : length
        return NSRange(location: start, length: max(0, min(end, length) - start))
    }

    /// UTF-16 offset for a 1-based `(line, col)` clamped to that line's content.
    public func offset(line: Int, col: Int) -> Int {
        let range = contentRange(forLine: line)
        let colOffset = max(0, min(col - 1, range.length))
        return range.location + colOffset
    }
}

/// Pure, testable text editing operations shared by the native editor and view model.
public enum EditorTextOps {
    public struct TextEdit: Equatable, Sendable {
        public let replaceRange: NSRange
        public let replacement: String
        public let newSelection: NSRange

        public init(replaceRange: NSRange, replacement: String, newSelection: NSRange) {
            self.replaceRange = replaceRange
            self.replacement = replacement
            self.newSelection = newSelection
        }
    }

    /// Toggles line comments for every non-blank line intersecting `selection`.
    public static func toggleLineComment(in text: String, selection: NSRange, mode: WorkspaceMode) -> TextEdit? {
        let nsStr = text as NSString
        guard selection.location != NSNotFound, NSMaxRange(selection) <= nsStr.length else { return nil }
        let (prefix, suffix) = mode.commentSyntax
        let lineRange = nsStr.lineRange(for: selection)
        guard lineRange.length > 0 else { return nil }
        let lines = nsStr.substring(with: lineRange).components(separatedBy: "\n")

        func isBlank(_ c: Character) -> Bool { c == " " || c == "\t" || c == "\r" }
        func parts(_ line: String) -> (String, String, String) {
            let indent = String(line.prefix(while: { $0 == " " || $0 == "\t" }))
            var content = String(line.dropFirst(indent.count))
            var trail = ""
            while let l = content.last, isBlank(l) {
                trail.insert(l, at: trail.startIndex)
                content.removeLast()
            }
            return (indent, content, trail)
        }
        func isCommented(_ content: String) -> Bool {
            guard content.hasPrefix(prefix) else { return false }
            guard let suffix else { return true }
            return content.count >= prefix.count + suffix.count && content.hasSuffix(suffix)
        }

        let nonEmpty = lines.map(parts).filter { !$0.1.isEmpty }
        let allCommented = !nonEmpty.isEmpty && nonEmpty.allSatisfy { isCommented($0.1) }

        let transformed = lines.map { line -> String in
            let (indent, content, trail) = parts(line)
            guard !content.isEmpty else { return line }
            var out = content
            if allCommented {
                out.removeFirst(prefix.count)
                if out.hasPrefix(" ") { out.removeFirst() }
                if let suffix {
                    out.removeLast(suffix.count)
                    if out.hasSuffix(" ") { out.removeLast() }
                }
            } else {
                out = suffix.map { "\(prefix) \(content) \($0)" } ?? "\(prefix) \(content)"
            }
            return indent + out + trail
        }.joined(separator: "\n")

        return TextEdit(
            replaceRange: lineRange,
            replacement: transformed,
            newSelection: NSRange(location: lineRange.location, length: (transformed as NSString).length)
        )
    }

    /// Indents or outdents lines intersecting `selection` by `indent` spaces (or one tab).
    public static func indentLines(
        in text: String,
        selection: NSRange,
        outdent: Bool,
        indentWidth: Int = 2
    ) -> TextEdit? {
        let nsStr = text as NSString
        guard selection.location != NSNotFound, NSMaxRange(selection) <= nsStr.length else { return nil }
        // If selection ends right at the start of a new line (after '\n'), don't indent that trailing line.
        var effectiveSel = selection
        if effectiveSel.length > 0,
           nsStr.character(at: NSMaxRange(effectiveSel) - 1) == 10 {
            effectiveSel.length -= 1
        }
        let lineRange = nsStr.lineRange(for: effectiveSel)
        let slice = nsStr.substring(with: lineRange)
        let hasTrailingNewline = slice.hasSuffix("\n")
        var lines = slice.components(separatedBy: "\n")
        if hasTrailingNewline { lines.removeLast() }

        let unit = String(repeating: " ", count: max(1, indentWidth))
        var changed = false
        let transformedLines = lines.map { line -> String in
            if outdent {
                if line.hasPrefix("\t") {
                    changed = true
                    return String(line.dropFirst())
                }
                var removeCount = 0
                for ch in line.prefix(indentWidth) where ch == " " { removeCount += 1 }
                if removeCount > 0 {
                    changed = true
                    return String(line.dropFirst(removeCount))
                }
                return line
            } else {
                changed = true
                return unit + line
            }
        }

        guard changed else { return nil }
        let replacement = transformedLines.joined(separator: "\n") + (hasTrailingNewline ? "\n" : "")
        let newLen = (replacement as NSString).length
        let newSel: NSRange
        if selection.length == 0 {
            let delta = newLen - lineRange.length
            let loc = max(lineRange.location, min(lineRange.location + newLen, selection.location + delta))
            newSel = NSRange(location: loc, length: 0)
        } else {
            newSel = NSRange(location: lineRange.location, length: hasTrailingNewline ? max(0, newLen - 1) : newLen)
        }
        return TextEdit(replaceRange: lineRange, replacement: replacement, newSelection: newSel)
    }

    /// Leading whitespace to insert after `\n` when pressing Return at `location`.
    public static func autoIndentPrefix(in text: String, at location: Int) -> String {
        let nsStr = text as NSString
        let clamped = max(0, min(location, nsStr.length))
        let lineRange = nsStr.lineRange(for: NSRange(location: clamped, length: 0))
        let beforeCaret = nsStr.substring(with: NSRange(location: lineRange.location, length: clamped - lineRange.location))
        return String(beforeCaret.prefix(while: { $0 == " " || $0 == "\t" }))
    }

    private static let taskRegex = try! NSRegularExpression(
        pattern: #"^(\s*(?:[-*+]|\d+[.)])\s+)\[( |x|X)\]"#
    )

    /// Finds the checkbox token `[ ]`/`[x]` on 1-based `line` of a Markdown document and returns its edit.
    public static func toggleMarkdownTask(in text: String, atLine line: Int, checked: Bool) -> TextEdit? {
        guard line > 0 else { return nil }
        let ns = text as NSString
        var location = 0
        var current = 1
        while current < line, location < ns.length {
            let range = ns.lineRange(for: NSRange(location: location, length: 0))
            location = NSMaxRange(range)
            current += 1
        }
        guard location < ns.length || (location == 0 && line == 1) else { return nil }
        let lineRange = ns.lineRange(for: NSRange(location: location, length: 0))
        let lineText = ns.substring(with: lineRange)
        let full = NSRange(location: 0, length: (lineText as NSString).length)
        guard let match = taskRegex.firstMatch(in: lineText, range: full),
              match.numberOfRanges >= 3 else { return nil }
        let markerEnd = NSMaxRange(match.range(at: 1))
        let bracketRange = NSRange(location: lineRange.location + markerEnd, length: 3)
        let replacement = checked ? "[x]" : "[ ]"
        return TextEdit(replaceRange: bracketRange, replacement: replacement, newSelection: NSRange(location: bracketRange.location, length: 0))
    }

    /// Represents a diagnostic highlight range tracked inside the active editor buffer.
    public struct TrackedDiagnostic: Equatable, Sendable {
        public var range: NSRange
        public var isWarning: Bool

        public init(range: NSRange, isWarning: Bool) {
            self.range = range
            self.isWarning = isWarning
        }
    }

    /// Shifts diagnostic highlight ranges after an edit (`editedRange` is post-edit, `delta` = newLength - oldLength).
    /// Ranges touched directly by the edit are adjusted or dropped when deleted so highlights never drift.
    public static func shiftDiagnostics(
        _ items: [TrackedDiagnostic],
        editedRange: NSRange,
        delta: Int,
        newLength: Int
    ) -> [TrackedDiagnostic] {
        let editStart = editedRange.location
        let newEditEnd = editedRange.location + editedRange.length
        let oldEditEnd = max(editStart, newEditEnd - delta)

        return items.compactMap { item in
            let rStart = item.range.location
            let rEnd = NSMaxRange(item.range)
            var next: NSRange
            if rEnd <= editStart {
                next = item.range
            } else if rStart >= oldEditEnd {
                next = NSRange(location: max(0, rStart + delta), length: item.range.length)
            } else if editStart <= rStart && oldEditEnd >= rEnd {
                // Entire diagnostic range was replaced/deleted.
                return nil
            } else if editStart >= rStart && oldEditEnd <= rEnd {
                // Edit happened strictly inside the diagnostic range.
                let updatedLen = max(0, item.range.length + delta)
                next = NSRange(location: rStart, length: updatedLen)
            } else if editStart < rStart {
                // Edit overlapped the start of the range.
                let remaining = max(0, rEnd - oldEditEnd)
                next = NSRange(location: newEditEnd, length: remaining)
            } else {
                // Edit overlapped the end of the range.
                next = NSRange(location: rStart, length: max(0, editStart - rStart))
            }
            guard next.location <= newLength else { return nil }
            let clampedLen = min(next.length, newLength - next.location)
            guard clampedLen > 0 else { return nil }
            return TrackedDiagnostic(range: NSRange(location: next.location, length: clampedLen), isWarning: item.isWarning)
        }
    }
}
