# Product

<!-- impeccable:product-schema 1 -->

## Platform

ios

## Users

Technical writers, students, researchers, and engineers on macOS who author LaTeX papers/snippets, Mermaid diagrams, and Markdown documents with math and diagrams, and want immediate live preview without setting up project folders or online editors.

## Product Purpose

Proof is a fast, native, offline-first macOS studio for LaTeX, Mermaid, and Markdown ("Source in. Page out."). It exists so users can launch the app and immediately start writing and previewing documents without being blocked by a welcome dialog or forced to create a folder on disk. Success means zero-friction entry into an instant scratchpad, one-click switching between LaTeX, Mermaid, and Markdown, saving to disk only when the user chooses (`⌘S`), and seamless scaling up to multi-file folder projects when opened.

## Positioning

Unlike web-based LaTeX editors (Overleaf) or folder-first IDEs (VS Code, Xcode), Proof runs 100% locally on macOS with native AppKit/PDFKit speed, instant scratchpad-first entry with zero setup friction, and a unified studio for LaTeX, Mermaid, and Markdown.

## Operating Context

- Launch directly into an instant, ready-to-type scratchpad window (no mandatory Welcome screen or folder-creation gate).
- Switch between LaTeX, Mermaid, and Markdown in one click while in scratchpad mode; save to disk only on `⌘S` (or Export).
- Adaptive workspace chrome: in scratchpad or single-file mode, the file sidebar stays hidden so the editor and live preview own the full window; opening a folder automatically reveals the sidebar with the file tree and document outline.
- Full support for opening existing files/folders via `⌘O`, Finder "Open With", drag-and-drop, and recents.

## Capabilities and Constraints

- Native macOS SwiftUI + AppKit app (`Package.swift` targets macOS 15.0+, built on macOS 27.3 / Xcode 27.3 with native Liquid Glass APIs available via `#available(macOS 26.0, *)`).
- LaTeX: Native PDFKit preview, forward/inverse SyncTeX, multi-file projects (`% !TEX root`, parent root discovery, Set as Main File), pdfLaTeX / XeLaTeX / LuaLaTeX, inline diagnostics with plain-English explanations, live KaTeX math snippet mode, PDF find & dark-mode inversion, sandboxed `latexmk` compilation.
- Mermaid: Offline bundled Mermaid canvas with pan/zoom, live syntax error banner, 2× PNG / SVG export.
- Markdown: Offline `markdown-it` + KaTeX + Mermaid preview with scroll sync, interactive task checkboxes with undo, workspace-scoped link navigation, PDF export.
- Editor: Native `NSTextView` with syntax highlighting, dynamic line-number gutter, auto-indent, line commenting (`⌘/`), encoding/line-ending preservation, crash recovery, external change detection.
- All existing unit tests in `Tests/ProofTests` must continue to pass.

## Brand Commitments

- **Visual direction pinned by user:** Complete redesign built around **Liquid Glass** (macOS's translucent optical glass material language — floating glass surfaces, specular rims, depth layering, clarity on both Light and Dark appearances).
- Free to rethink all existing UI chrome, layout, and flows from the ground up.

## Evidence on Hand

- Sample files in `samples/` (`main.tex`, `flow.mmd`, `notes.md`, `chapters/chapter.tex`, `snippets/snippet.tex`, `refs.bib`).
- Existing `ProofCore` logic and unit tests in `Tests/ProofTests/`.

## Product Principles

1. **Instant entry, zero ceremony:** Launching Proof puts a live cursor and live preview in front of the user immediately — never a folder dialog or gatekeeper screen.
2. **Adaptive chrome:** The interface scales with the task — clean dual-pane canvas for scratchpads and single files, full file tree + outline sidebar when working inside a folder.
3. **Mode fluidity:** Switching between LaTeX, Mermaid, and Markdown in a scratchpad is a single click, keeping momentum unbroken.
4. **Native macOS Liquid Glass craft:** Controls float as tactile translucent glass over content so the document and rendered page remain the hero.
5. **Offline, deterministic, and fast:** Every render, compile, and export runs locally with clear state feedback and zero clutter.
