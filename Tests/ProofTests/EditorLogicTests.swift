import Foundation
import ProofCore
import XCTest

final class EditorLogicTests: XCTestCase {
    // MARK: - LineIndex

    func testLineIndexRebuildAndIncrementalEdits() {
        var text = "alpha\nbeta\ngamma"
        var index = LineIndex()
        index.rebuild(from: text)
        XCTAssertEqual(index.starts, [0, 6, 11])
        XCTAssertEqual(index.lineCount, 3)
        XCTAssertEqual(index.lineAndColumn(at: 0).line, 1)
        XCTAssertEqual(index.lineAndColumn(at: 0).col, 1)
        XCTAssertEqual(index.lineAndColumn(at: 8).line, 2)
        XCTAssertEqual(index.lineAndColumn(at: 8).col, 3)
        XCTAssertEqual(index.contentRange(forLine: 2), NSRange(location: 6, length: 4))
        XCTAssertEqual(index.offset(line: 2, col: 3), 8)
        XCTAssertEqual(index.offset(line: 2, col: 99), 10)

        // Insert a multi-line chunk in the middle of "beta".
        let mutable = NSMutableString(string: text)
        let inserted = "X\nY\n"
        mutable.replaceCharacters(in: NSRange(location: 8, length: 0), with: inserted)
        index.applyEdit(
            editedRange: NSRange(location: 8, length: (inserted as NSString).length),
            delta: (inserted as NSString).length,
            newText: mutable
        )
        var fresh = LineIndex()
        text = mutable as String
        fresh.rebuild(from: text)
        XCTAssertEqual(index.starts, fresh.starts)
        XCTAssertEqual(index.length, fresh.length)

        // Delete across multiple newlines.
        mutable.replaceCharacters(in: NSRange(location: 4, length: 9), with: "")
        index.applyEdit(editedRange: NSRange(location: 4, length: 0), delta: -9, newText: mutable)
        fresh.rebuild(from: mutable as String)
        XCTAssertEqual(index.starts, fresh.starts)
        XCTAssertEqual(index.length, fresh.length)
    }

    // MARK: - Commenting, Indenting & Auto-Indent

    func testToggleLineCommentAcrossModes() {
        let tex = "  \\section{A}\n  body"
        let sel = NSRange(location: 0, length: (tex as NSString).length)
        let commented = EditorTextOps.toggleLineComment(in: tex, selection: sel, mode: .latex)
        XCTAssertEqual(commented?.replacement, "  % \\section{A}\n  % body")

        let uncommented = EditorTextOps.toggleLineComment(
            in: commented!.replacement,
            selection: commented!.newSelection,
            mode: .latex
        )
        XCTAssertEqual(uncommented?.replacement, tex)

        let md = "hello"
        let mdComment = EditorTextOps.toggleLineComment(in: md, selection: NSRange(location: 0, length: 5), mode: .markdown)
        XCTAssertEqual(mdComment?.replacement, "<!-- hello -->")
        let mdUncomment = EditorTextOps.toggleLineComment(
            in: mdComment!.replacement,
            selection: mdComment!.newSelection,
            mode: .markdown
        )
        XCTAssertEqual(mdUncomment?.replacement, md)
    }

    func testIndentAndOutdentLines() {
        let src = "a\nb\nc\n"
        let sel = NSRange(location: 0, length: 4) // covers "a\nb\n" — trailing newline must not pull in "c"
        let indented = EditorTextOps.indentLines(in: src, selection: sel, outdent: false)
        XCTAssertEqual(indented?.replaceRange, NSRange(location: 0, length: 4))
        XCTAssertEqual(indented?.replacement, "  a\n  b\n")

        let outdented = EditorTextOps.indentLines(in: "  a\n\tb\n", selection: NSRange(location: 0, length: 7), outdent: true)
        XCTAssertEqual(outdented?.replacement, "a\nb\n")

        // Outdenting already-unindented lines returns nil (no-op).
        XCTAssertNil(EditorTextOps.indentLines(in: "plain", selection: NSRange(location: 0, length: 0), outdent: true))
    }

    func testAutoIndentPrefix() {
        let src = "    indented line\n\ttabbed"
        XCTAssertEqual(EditorTextOps.autoIndentPrefix(in: src, at: 17), "    ")
        XCTAssertEqual(EditorTextOps.autoIndentPrefix(in: src, at: 2), "  ")
        XCTAssertEqual(EditorTextOps.autoIndentPrefix(in: src, at: 24), "\t")
    }

    // MARK: - Markdown Task Toggling

    func testToggleMarkdownTaskAnchoredToListMarker() {
        let md = "- [ ] First\n  2. [x] Second [ ] literal\nNot a task [ ] here\n"
        let e1 = EditorTextOps.toggleMarkdownTask(in: md, atLine: 1, checked: true)
        XCTAssertEqual(e1?.replacement, "[x]")
        XCTAssertEqual((md as NSString).substring(with: e1!.replaceRange), "[ ]")

        let e2 = EditorTextOps.toggleMarkdownTask(in: md, atLine: 2, checked: false)
        XCTAssertEqual(e2?.replacement, "[ ]")
        XCTAssertEqual((md as NSString).substring(with: e2!.replaceRange), "[x]")

        // Line 3 is not a list item; must not match the literal "[ ]".
        XCTAssertNil(EditorTextOps.toggleMarkdownTask(in: md, atLine: 3, checked: true))
    }

    // MARK: - Diagnostic Shifting

    func testShiftDiagnosticsOnEdit() {
        let items = [
            EditorTextOps.TrackedDiagnostic(range: NSRange(location: 0, length: 5), isWarning: false),
            EditorTextOps.TrackedDiagnostic(range: NSRange(location: 20, length: 10), isWarning: true),
        ]
        // Insert 4 characters at offset 10 (between the two diagnostics).
        let shifted = EditorTextOps.shiftDiagnostics(items, editedRange: NSRange(location: 10, length: 4), delta: 4, newLength: 40)
        XCTAssertEqual(shifted.count, 2)
        XCTAssertEqual(shifted[0].range, NSRange(location: 0, length: 5))
        XCTAssertEqual(shifted[1].range, NSRange(location: 24, length: 10))

        // Delete across the entire second diagnostic.
        let afterDelete = EditorTextOps.shiftDiagnostics(shifted, editedRange: NSRange(location: 20, length: 0), delta: -20, newLength: 20)
        XCTAssertEqual(afterDelete.count, 1)
        XCTAssertEqual(afterDelete[0].range, NSRange(location: 0, length: 5))
    }

    // MARK: - File Name Validation & PDF Zoom Steps

    func testFileNameValidationSupportsSupportFilesAndFolders() {
        XCTAssertEqual(try? FileNameValidator.validateNewFileName("chap1", mode: .latex).get(), "chap1.tex")
        XCTAssertEqual(FileNameValidator.validateNewFileName("bad/name.tex", mode: .latex), .failure(.invalidCharacters(isFolder: false)))
        XCTAssertEqual(
            FileNameValidator.validateNewFileName("notes.md", mode: .latex),
            .failure(.disallowedExtension(mode: .latex, allowed: WorkspaceMode.latex.extensions))
        )

        // Support files (e.g. .png, .csv) can be renamed inside a LaTeX project.
        XCTAssertEqual(
            try? FileNameValidator.validateRename("fig2.png", originalPath: "/p/fig1.png", isDirectory: false, mode: .latex).get(),
            "fig2.png"
        )
        XCTAssertEqual(
            try? FileNameValidator.validateRename("fig2", originalPath: "/p/fig1.png", isDirectory: false, mode: .latex).get(),
            "fig2.png"
        )
        XCTAssertEqual(
            try? FileNameValidator.validateRename("chapters_v2", originalPath: "/p/chapters", isDirectory: true, mode: .latex).get(),
            "chapters_v2"
        )
        XCTAssertEqual(
            FileNameValidator.validateFolderName("a:b"),
            .failure(.invalidCharacters(isFolder: true))
        )
    }

    func testPDFZoomSteps() {
        XCTAssertEqual(PDFZoomSteps.step(from: 1.0, zoomIn: true), 1.1)
        XCTAssertEqual(PDFZoomSteps.step(from: 1.0, zoomIn: false), 0.9)
        XCTAssertEqual(PDFZoomSteps.step(from: 8.0, zoomIn: true), 10.0)
        XCTAssertEqual(PDFZoomSteps.step(from: 0.4, zoomIn: false), 0.32, accuracy: 0.0001)
    }
}
