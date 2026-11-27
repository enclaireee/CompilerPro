<p align="center">
  <img src="brand/proof-banner.svg" alt="Proof — LaTeX, Mermaid, and Markdown studio for macOS" width="100%" />
</p>

<h1 align="center">Proof</h1>

<p align="center">
  <strong>Source in. Page out.</strong><br />
  A fast, native, offline-first macOS studio for <strong>LaTeX</strong>, <strong>Mermaid</strong>, and <strong>Markdown</strong>.
</p>

---

## Features

- **LaTeX**: Native PDFKit preview with forward/inverse SyncTeX, multi-file projects (`% !TEX root`, parent root discovery, or explicit **Set as Main File**), pdfLaTeX / XeLaTeX / LuaLaTeX (`% !TEX program` & `% !TEX TS-program`), inline diagnostics with plain-English explanations, live KaTeX math snippet mode, PDF find & dark-mode inversion, and sandboxed `latexmk` builds (`-no-shell-escape`, `openin_any=p`, `openout_any=p`).
- **Mermaid**: Bundled offline Mermaid canvas with pan/zoom, trackpad pinch, live syntax error banner, and 2× PNG / SVG export.
- **Markdown**: Live `markdown-it` + KaTeX + on-demand Mermaid preview with block-level DOM diffing, scroll sync, interactive task checkboxes with full undo support, workspace-scoped link navigation, and print-styled PDF export.
- **Native macOS Editor**: Non-contiguous `NSTextView` layout, incremental line index, dynamic gutter width, auto-indent, `Tab`/`Shift-Tab` indentation, line commenting (`⌘/`), atomic `fsync` saves preserving encoding (UTF-8, UTF-8 BOM, UTF-16, Windows-1252, ISO Latin-1) and line endings (LF/CRLF/CR), crash recovery snapshots, and live external-change detection.

## Requirements

- macOS 15.0+
- Swift 5.10+ (Xcode 16+)
- Optional: [MacTeX / TeX Live](https://www.tug.org/mactex/) for compiling LaTeX documents to PDF

## Building & Testing

```bash
# Run unit tests
swift test

# Run directly from source
swift run Proof

# Build ad-hoc signed Proof.app bundle in build/Proof.app
Scripts/build-app.sh

# Build release artifacts (.app, .dmg, .zip)
Scripts/build-app.sh --dist
```

To rebuild the macOS iconset and `AppIcon.icns` from the master artwork:

```bash
brand/icon/build-icons.sh
```

To run the memory-growth smoke test (requires Accessibility permission for the terminal):

```bash
Scripts/memcheck.sh build/Proof.app
```

## Brand & Identity

See [`brand/brand.md`](brand/brand.md) and open [`brand/brand-board.html`](brand/brand-board.html) in a browser for the 100% code-generated minimalist **Proof Box (`□∎`)** brand system, SVG assets, and icon build pipeline.
