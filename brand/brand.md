# Proof — Brand & Identity System (v3)

**Name:** Proof  
**Tagline:** Source in. Page out.  
**One-liner:** LaTeX, Mermaid, and Markdown — compiled offline on your Mac with live preview.

---

## 1. Philosophy

A *proof* is both the printed sheet you check before publication and the mathematical demonstration a LaTeX paper establishes.

Every visual asset in Proof's identity is **100% code-generated** from exact mathematical SVG and CoreGraphics geometry — zero AI imagery, zero raster textures, zero visual clutter.

---

## 2. The Mark: The Proof Box (`□∎`)

**Two shapes. Two colors. Zero letters.**

- **Outer Open Frame (`□`)**: The page, the canvas, the mathematical proof scope (`420 × 420 px`, `50 px` stroke, `64 px` corner radius).
- **Inner Solid Square (`∎`)**: The Halmos Q.E.D. tombstone anchored in the bottom-right corner — the exact place `\qed` sits at the conclusion of every LaTeX proof (`164 × 164 px`, `26 px` corner radius).
- **Tile**: Apple continuous superellipse (`1024 × 1024 px` canvas, `824 × 824 px` tile, `n = 5.0`), matte obsidian-charcoal (`#191B20` → `#0B0C0F`) with a whisper-thin `13%` white inner rim so it stays crisp on both Light and Dark macOS Docks.
- **Small sizes (`16–32 px`)**: Rendered with an optically heavier cut (`62 px` stroke, `180 px` inner square) so both shapes remain razor-sharp in Finder and menus.

---

## 3. Color & Typography

Monochrome-first macOS native craft: let the user's documents carry the color.

| Token | Value | Role |
| --- | --- | --- |
| **Obsidian** | `#191B20` → `#0B0C0F` | App icon tile, brand banner |
| **Pure White** | `#FFFFFF` | Proof Box mark & dark-surface display type |
| **System Semantic Colors** | macOS Light / Dark | All app chrome, controls, and user accent |
| **Mode Badges** | Blue (LaTeX) · Pink (Mermaid) · Indigo (Markdown) | Recents & New Project template cards |

- **Display / Wordmark:** SF Pro Display · Semibold · `-1.0 pt` tracking
- **Interface:** SF Pro Text · Regular / Medium · `13 pt`
- **Source & Metrics:** SF Mono · Regular · `13 pt`

---

## 4. Assets & Deterministic Build

```text
brand/
  brand.md                      Brand & identity specification
  brand-board.html              Interactive dark/light brand showcase (all-SVG)
  proof-banner.svg              Hand-coded 3.8 KB SVG hero banner
  icon/
    proof-icon.svg              1.4 KB vector app icon
    proof-mark.svg              4-line monochrome Proof Box symbol
    build-icons.sh              Deterministic Swift/CoreGraphics + iconutil builder
    proof-icon-1024.png         Rendered 1024 px macOS icon
    AppIcon.icns                Compiled .icns (synced to Sources/Proof/Resources/)
    Proof.iconset/              Complete macOS iconset (16 px – 512@2x)
    old-compilerpro.png         Legacy v1 icon (for comparison)
```

Rebuild the macOS `.iconset` and `.icns` directly from code:

```bash
brand/icon/build-icons.sh
```
