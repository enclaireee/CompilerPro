# Design System — Proof (Liquid Glass)

## Philosophy

Proof is a native macOS **Operate**-mode studio for LaTeX, Mermaid, and Markdown. The interface recedes behind translucent **Liquid Glass** surfaces so the user's source code and rendered output own the entire window.

## Surface & Material System (`Sources/Proof/Views/LiquidGlass.swift`)

- **Native macOS 26+ Liquid Glass**: Uses `.glassEffect(.regular, in: ...)` and `GlassEffectContainer` (`GlassGroup`) for floating HUDs, mode switcher capsules, preview controls, and build drawers, plus `.buttonStyle(.glass)` and `.buttonStyle(.glassProminent)` for actions.
- **macOS 15 Optical Fallback**: `.ultraThinMaterial` paired with a `0.75 pt` top-to-bottom specular highlight stroke (`white 65% → 18%` in Light, `24% → 6%` in Dark) and soft elevation shadows.
- **Radii**:
  - Pills / Capsules (`StatusBar`, `ScratchpadModeSwitcher`, `PDFPreviewControls`, snippet badge): `Capsule()`
  - Floating Panels (`BuildPanel`, empty-state cards): `16–18 pt` continuous
  - Inset Banners & Rows (`texMissingBanner`, `WorkspaceHubPopover` rows): `8–12 pt` continuous

## Color & Mode Tints (`Sources/Proof/Brand.swift`)

Restrained monochrome macOS Light/Dark canvas with optical mode tints reserved for active indicators, selection pills, and badges:

| Mode | Token | RGB | Role |
| --- | --- | --- | --- |
| LaTeX | `WorkspaceMode.latex.brandTint` | `rgb(46, 122, 245)` | Mode switcher pill, compile CTA, PDF highlights |
| Mermaid | `WorkspaceMode.mermaid.brandTint` | `rgb(219, 61, 138)` | Mode switcher pill, diagram badges |
| Markdown | `WorkspaceMode.markdown.brandTint` | `rgb(97, 97, 235)` | Mode switcher pill, document badges |
| Semantic Error | `.red` | System Red | Build error HUD pill, Mermaid syntax error glass card |
| Semantic Warning | `.orange` | System Orange | MacTeX missing glass banner, TeX readiness dot |

## Typography

- **Interface**: SF Pro (`headline`, `callout`, `caption`, `caption2`) with `.monospacedDigit()` for line/column metrics, word counts, page numbers, and zoom percentages.
- **Editor & Build Logs**: SF Mono (`13 pt` default, configurable `10–24 pt`).

## UX Architecture

1. **Zero-Friction Scratchpad Launch**: Launching Proof opens directly into a full-size live scratchpad window (`1280 × 820`) with no Welcome gate and no folder dialog.
2. **One-Click Mode Switcher**: In scratchpad mode, a centered Liquid Glass pill (`LaTeX` | `Mermaid` | `Markdown`) switches modes while preserving per-mode draft buffers in memory.
3. **Adaptive Sidebar**: Hidden by default in scratchpad and single-file workspaces so editor + preview fill the canvas; shown automatically when opening a folder.
4. **Workspace Hub Popover**: Replaces the modal Welcome window with a compact toolbar popover for saving scratchpads, opening files/folders, browsing recents, and checking TeX Live status.
5. **Floating Glass HUDs**: Bottom status metrics, LaTeX build feedback, PDF search/page controls, and the resizable Problems/Log drawer float over full-bleed editor and preview panes.
