// Draws the BWatch app icon at 1024×1024 and writes it as PNG.
// Usage: swift tool/make_app_icon.swift <output.png>
import CoreGraphics
import Foundation
import ImageIO

let size = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "app_icon_1024.png"

let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
  CGColor(colorSpace: cs, components: [CGFloat((hex >> 16) & 0xff) / 255, CGFloat((hex >> 8) & 0xff) / 255,
                                       CGFloat(hex & 0xff) / 255, a])!
}
func gradient(_ colors: [CGColor], _ locs: [CGFloat]) -> CGGradient {
  CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: locs)!
}

// Apple's macOS icon grid: an 824 pt rounded square centred on a 1024 canvas.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)

// Drop shadow under the tile.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 34, color: rgb(0x000000, 0.35))
ctx.addPath(tilePath)
ctx.setFillColor(rgb(0x4338CA))
ctx.fillPath()
ctx.restoreGState()

// Background: violet at the top left to deep indigo at the bottom right.
ctx.saveGState()
ctx.addPath(tilePath)
ctx.clip()
ctx.drawLinearGradient(gradient([rgb(0x8B5CF6), rgb(0x6366F1), rgb(0x312E81)], [0, 0.45, 1]),
                       start: CGPoint(x: 160, y: 924), end: CGPoint(x: 864, y: 100), options: [])
// Soft light from the top left.
ctx.drawRadialGradient(gradient([rgb(0xFFFFFF, 0.28), rgb(0xFFFFFF, 0)], [0, 1]),
                       startCenter: CGPoint(x: 260, y: 820), startRadius: 0,
                       endCenter: CGPoint(x: 260, y: 820), endRadius: 560, options: [])

// Faint chart grid.
ctx.setStrokeColor(rgb(0xFFFFFF, 0.08))
ctx.setLineWidth(6)
for y in [330.0, 500.0, 670.0] {
  ctx.move(to: CGPoint(x: 190, y: y))
  ctx.addLine(to: CGPoint(x: 834, y: y))
}
ctx.strokePath()

// Candlestick bars rising from the bottom.
let bars: [(x: CGFloat, low: CGFloat, high: CGFloat, bodyLow: CGFloat, bodyHigh: CGFloat)] = [
  (250, 190, 360, 220, 320), (360, 230, 430, 260, 390), (470, 210, 400, 240, 350),
  (580, 270, 520, 300, 470), (690, 330, 630, 360, 590),
]
for b in bars {
  ctx.setFillColor(rgb(0xFFFFFF, 0.13))
  ctx.fill(CGRect(x: b.x - 5, y: b.low, width: 10, height: b.high - b.low))
  let body = CGRect(x: b.x - 30, y: b.bodyLow, width: 60, height: b.bodyHigh - b.bodyLow)
  ctx.addPath(CGPath(roundedRect: body, cornerWidth: 12, cornerHeight: 12, transform: nil))
  ctx.setFillColor(rgb(0xFFFFFF, 0.16))
  ctx.fillPath()
}

// The trend line, ending in an up-right arrow corner (as in the menu-bar icon).
let pts = [CGPoint(x: 205, y: 395), CGPoint(x: 405, y: 575), CGPoint(x: 535, y: 470), CGPoint(x: 790, y: 735)]
let line = CGMutablePath()
line.addLines(between: pts)

// Glow under the line, fading towards the bottom.
let area = CGMutablePath()
area.addLines(between: pts)
area.addLine(to: CGPoint(x: pts.last!.x, y: 100))
area.addLine(to: CGPoint(x: pts.first!.x, y: 100))
area.closeSubpath()
ctx.saveGState()
ctx.addPath(area)
ctx.clip()
ctx.drawLinearGradient(gradient([rgb(0xFFFFFF, 0.24), rgb(0xFFFFFF, 0)], [0, 1]),
                       start: CGPoint(x: 0, y: 735), end: CGPoint(x: 0, y: 330), options: [])
ctx.restoreGState()

// Green glow at the tip: the "time to sell" signal.
let tip = pts.last!
ctx.drawRadialGradient(gradient([rgb(0x34D399, 1), rgb(0x10B981, 0.55), rgb(0x10B981, 0)], [0, 0.35, 1]),
                       startCenter: tip, startRadius: 0, endCenter: tip, endRadius: 230, options: [])

ctx.setLineCap(.round)
ctx.setLineJoin(.round)
ctx.setLineWidth(62)

// Line shadow for depth.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 22, color: rgb(0x1E1B4B, 0.55))
ctx.addPath(line)
ctx.move(to: CGPoint(x: tip.x - 175, y: tip.y))
ctx.addLine(to: tip)
ctx.addLine(to: CGPoint(x: tip.x, y: tip.y - 175))
ctx.setStrokeColor(rgb(0xFFFFFF))
ctx.strokePath()
ctx.restoreGState()

ctx.restoreGState()

// Thin inner highlight along the tile edge.
ctx.addPath(CGPath(roundedRect: tile.insetBy(dx: 2, dy: 2), cornerWidth: 183, cornerHeight: 183, transform: nil))
ctx.setStrokeColor(rgb(0xFFFFFF, 0.18))
ctx.setLineWidth(4)
ctx.strokePath()

let image = ctx.makeImage()!
let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: out) as CFURL, "public.png" as CFString, 1, nil)!
CGImageDestinationAddImage(dest, image, nil)
guard CGImageDestinationFinalize(dest) else { fatalError("could not write \(out)") }
print("wrote \(out)")
