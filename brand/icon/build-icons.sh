#!/bin/zsh
# Procedurally renders Proof's ultra-minimalist macOS icon (1024 px master,
# full Proof.iconset, and AppIcon.icns synced into Sources/Proof/Resources/)
# directly from mathematical CoreGraphics geometry — zero external assets.
set -euo pipefail
cd "$(dirname "$0")"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/render_icon.swift" <<'SWIFT'
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count == 2 else {
    fputs("usage: render_icon <out-dir>\n", stderr)
    exit(1)
}

let outDir = CommandLine.arguments[1]
let colorSpace = CGColorSpaceCreateDeviceRGB()

func rgba(_ hex: UInt32, _ alpha: CGFloat = 1.0) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
        green: CGFloat((hex >> 8) & 0xFF) / 255.0,
        blue: CGFloat(hex & 0xFF) / 255.0,
        alpha: alpha
    )
}

func gradient(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
    CGGradient(colorsSpace: colorSpace, colors: stops.map(\.1) as CFArray, locations: stops.map(\.0))!
}

/// Apple-style continuous superellipse (squircle) path.
func squirclePath(in rect: CGRect, n: CGFloat = 5.0, steps: Int = 512) -> CGPath {
    let path = CGMutablePath()
    let rx = rect.width / 2.0, ry = rect.height / 2.0
    let cx = rect.midX, cy = rect.midY
    let exp = 2.0 / n
    for i in 0...steps {
        let theta = (CGFloat(i) / CGFloat(steps)) * 2.0 * .pi
        let c = cos(theta), s = sin(theta)
        let x = cx + (c >= 0 ? 1 : -1) * rx * pow(abs(c), exp)
        let y = cy + (s >= 0 ? 1 : -1) * ry * pow(abs(s), exp)
        if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
    }
    path.closeSubpath()
    return path
}

func makeContext(size: Int) -> CGContext {
    let ctx = CGContext(
        data: nil, width: size, height: size,
        bitsPerComponent: 8, bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.interpolationQuality = .high
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    return ctx
}

/// Draws the ultra-minimalist Proof Box (open page frame + bottom-right Q.E.D. tombstone ∎).
func renderIcon(size: Int, compact: Bool = false) -> CGImage {
    let ctx = makeContext(size: 1024)
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = squirclePath(in: tile)

    // Grounded macOS Dock shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 26, color: rgba(0x000000, 0.30))
    ctx.addPath(tilePath)
    ctx.setFillColor(rgba(0x0B0C0F))
    ctx.fillPath()
    ctx.restoreGState()

    // Tile interior
    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()

    // Matte obsidian-charcoal vertical tone
    ctx.drawLinearGradient(
        gradient([(0, rgba(0x191B20)), (1, rgba(0x0B0C0F))]),
        start: CGPoint(x: 512, y: tile.maxY),
        end: CGPoint(x: 512, y: tile.minY),
        options: []
    )
    // Whisper top light catch
    ctx.drawLinearGradient(
        gradient([(0, rgba(0xFFFFFF, 0.08)), (0.38, rgba(0xFFFFFF, 0.0))]),
        start: CGPoint(x: 512, y: tile.maxY),
        end: CGPoint(x: 512, y: tile.minY),
        options: []
    )

    // Optically heavier cut for 16px and 32px
    let frameSize: CGFloat = compact ? 452 : 420
    let strokeWidth: CGFloat = compact ? 62 : 50
    let frameRadius: CGFloat = compact ? 70 : 64
    let frameOrigin = (1024 - frameSize) / 2.0
    let frameRect = CGRect(x: frameOrigin, y: frameOrigin, width: frameSize, height: frameSize)

    // CoreGraphics y-axis is bottom-up, so bottom-right is (high x, low y).
    let qedSize: CGFloat = compact ? 180 : 164
    let qedRadius: CGFloat = compact ? 28 : 26
    let innerEdge = frameOrigin + strokeWidth / 2.0
    let qedInset: CGFloat = compact ? 50 : 62
    let qedX = (frameOrigin + frameSize - strokeWidth / 2.0) - qedInset - qedSize
    let qedY = innerEdge + qedInset
    let qedRect = CGRect(x: qedX, y: qedY, width: qedSize, height: qedSize)

    // Outer open proof frame
    ctx.addPath(CGPath(roundedRect: frameRect, cornerWidth: frameRadius, cornerHeight: frameRadius, transform: nil))
    ctx.setStrokeColor(rgba(0xFFFFFF))
    ctx.setLineWidth(strokeWidth)
    ctx.strokePath()

    // Solid Q.E.D. tombstone (∎)
    ctx.addPath(CGPath(roundedRect: qedRect, cornerWidth: qedRadius, cornerHeight: qedRadius, transform: nil))
    ctx.setFillColor(rgba(0xFFFFFF))
    ctx.fillPath()

    // Hairline inner bezel (keeps dark squircle legible on dark macOS Docks)
    let rimPath = squirclePath(in: tile.insetBy(dx: 1.5, dy: 1.5))
    ctx.addPath(rimPath)
    ctx.setLineWidth(3)
    ctx.setStrokeColor(rgba(0xFFFFFF, 0.13))
    ctx.strokePath()
    ctx.restoreGState()

    let master = ctx.makeImage()!
    if size == 1024 { return master }
    let scaled = makeContext(size: size)
    scaled.draw(master, in: CGRect(x: 0, y: 0, width: size, height: size))
    return scaled.makeImage()!
}

func savePNG(_ image: CGImage, to path: String) {
    let rep = NSBitmapImageRep(cgImage: image)
    guard let data = rep.representation(using: .png, properties: [:]) else { exit(1) }
    try! data.write(to: URL(fileURLWithPath: path))
}

for s in [1024, 512, 256, 128, 64] {
    savePNG(renderIcon(size: s, compact: false), to: "\(outDir)/\(s).png")
}
for s in [32, 16] {
    savePNG(renderIcon(size: s, compact: true), to: "\(outDir)/\(s).png")
}
SWIFT

swift "$TMP/render_icon.swift" "$TMP"

rm -rf Proof.iconset
mkdir -p Proof.iconset

cp "$TMP/16.png"   Proof.iconset/icon_16x16.png
cp "$TMP/32.png"   Proof.iconset/icon_16x16@2x.png
cp "$TMP/32.png"   Proof.iconset/icon_32x32.png
cp "$TMP/64.png"   Proof.iconset/icon_32x32@2x.png
cp "$TMP/128.png"  Proof.iconset/icon_128x128.png
cp "$TMP/256.png"  Proof.iconset/icon_128x128@2x.png
cp "$TMP/256.png"  Proof.iconset/icon_256x256.png
cp "$TMP/512.png"  Proof.iconset/icon_256x256@2x.png
cp "$TMP/512.png"  Proof.iconset/icon_512x512.png
cp "$TMP/1024.png" Proof.iconset/icon_512x512@2x.png
cp "$TMP/1024.png" proof-icon-1024.png

iconutil -c icns Proof.iconset -o AppIcon.icns
cp AppIcon.icns ../../Sources/Proof/Resources/AppIcon.icns

echo "Built ultra-minimalist code-generated Proof.iconset, AppIcon.icns, and proof-icon-1024.png"
