<p align="center">
  <img src="brand/proof-banner.svg" alt="Proof — LaTeX, Mermaid, and Markdown studio for macOS" width="100%" />
</p>

<h1 align="center">Proof</h1>

<p align="center">
  <strong>Source in. Page out.</strong><br />
  A fast, native, offline-first macOS studio for <strong>LaTeX</strong>, <strong>Mermaid</strong>, and <strong>Markdown</strong>.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/platform-macOS-1f2328?style=flat-square" alt="macOS" />
  <img src="https://img.shields.io/badge/Swift-5.10%2B-1f2328?style=flat-square&logo=swift&logoColor=white" alt="Swift 5.10+" />
  <img src="https://img.shields.io/badge/offline--first-local%20only-1f2328?style=flat-square" alt="Offline-first" />
</p>

---

Proof opens directly into an instant scratchpad with zero project-setup friction. Switch between **LaTeX**, **Mermaid**, and **Markdown** in one window, save to disk only when you choose (`⌘S`), and scale seamlessly up to multi-file folder projects when needed.

## Features

- **LaTeX**
  - Native **PDFKit** preview with forward/inverse **SyncTeX**
  - Multi-file projects via `% !TEX root`, parent root discovery, or explicit **Set as Main File**
  - Engine selection for `pdfLaTeX`, `XeLaTeX`, and `LuaLaTeX` (`% !TEX program` & `% !TEX TS-program`)
  - Sandboxed `latexmk` builds (`-no-shell-escape`, `openin_any=p`, `openout_any=p`)
  - Inline diagnostics with plain-English explanations, live KaTeX math snippet mode, PDF find, and dark-mode inversion
- **Mermaid**
  - Bundled offline Mermaid canvas with pan/zoom and trackpad pinch
  - Live syntax error banner and **2× PNG / SVG** export
- **Markdown**
  - Live `markdown-it` + KaTeX + on-demand Mermaid preview with block-level DOM diffing
  - Bidirectional scroll sync, interactive task checkboxes with full undo support, workspace-scoped link navigation, and print-styled PDF export
- **Native macOS Editor**
  - Non-contiguous `NSTextView` layout, incremental line index, dynamic gutter width, auto-indent, `Tab` / `Shift-Tab` indentation, and line commenting (`⌘/`)
  - Atomic `fsync` saves preserving encoding (UTF-8, UTF-8 BOM, UTF-16, Windows-1252, ISO Latin-1) and line endings (`LF` / `CRLF` / `CR`)
  - Crash-recovery snapshots and live external-change detection

## Requirements

- **macOS 26.0+** (per `Package.swift` deployment target)
- **Swift 5.10+** (Xcode 16+)
- Optional: [MacTeX / TeX Live](https://www.tug.org/mactex/) for compiling LaTeX documents to PDF

## Quick Start

```bash
# Run unit tests
swift test

# Run directly from source
swift run Proof

# Build ad-hoc signed app bundle at build/Proof.app
Scripts/build-app.sh

# Build release artifacts (.app, .dmg, .zip)
Scripts/build-app.sh --dist
```

## Architecture

```text
CompilerPro/
├── Package.swift         # Swift Package manifest (ProofCore, Proof, ProofTests)
├── Sources/
│   ├── ProofCore/        # Document model, indexing, LaTeX/SyncTeX & diagnostics logic
│   └── Proof/            # AppKit/SwiftUI UI, PDFKit preview, bundled web resources
├── Tests/
│   └── ProofTests/       # Unit tests for ProofCore
├── Scripts/
│   ├── build-app.sh      # App bundle & distribution packaging script
│   └── memcheck.sh       # Memory-growth smoke test
├── brand/                # Proof Box (□∎) SVG brand system & icon build pipeline
└── samples/              # Sample LaTeX, Mermaid, and Markdown documents
```

## Developer Scripts

```bash
# Rebuild the macOS iconset and AppIcon.icns from master artwork
brand/icon/build-icons.sh

# Run the memory-growth smoke test (requires Accessibility permission for terminal)
Scripts/memcheck.sh build/Proof.app
```

## Documentation & Brand

- [`PRODUCT.md`](PRODUCT.md) — Product positioning, user context, and core flows
- [`DESIGN.md`](DESIGN.md) — Visual design system and interface conventions
- [`brand/brand.md`](brand/brand.md) — **Proof Box (`□∎`)** brand system (open [`brand/brand-board.html`](brand/brand-board.html) in a browser to preview)
