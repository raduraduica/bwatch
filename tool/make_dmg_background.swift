// Draws the installer window background (660×400 pt, @2x) with an arrow from
// the app to the Applications folder.
// Usage: swift tool/make_dmg_background.swift <output.png>
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "dmg_background.png"
let w = 660.0, h = 400.0, scale = 2.0

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(w * scale), pixelsHigh: Int(h * scale),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: w, height: h)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

// Soft lavender gradient, like the app.
NSGradient(colors: [NSColor(srgbRed: 0.97, green: 0.96, blue: 1.0, alpha: 1),
                    NSColor(srgbRed: 0.90, green: 0.89, blue: 0.99, alpha: 1)])!
  .draw(in: NSRect(x: 0, y: 0, width: w, height: h), angle: -90)

func text(_ s: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, y: Double) {
  let p = NSMutableParagraphStyle()
  p.alignment = .center
  let a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: weight),
                                          .foregroundColor: color, .paragraphStyle: p]
  NSAttributedString(string: s, attributes: a).draw(in: NSRect(x: 0, y: y, width: w, height: size * 1.6))
}

let ink = NSColor(srgbRed: 0.20, green: 0.18, blue: 0.40, alpha: 1)
text("Install BWatch", size: 24, weight: .bold, color: ink, y: h - 62)
text("Drag BWatch onto the Applications folder", size: 13, weight: .regular,
     color: ink.withAlphaComponent(0.7), y: h - 88)

// Arrow between the two icons (icons sit at x 170 and 490, y 200 from the top).
let accent = NSColor(srgbRed: 0.36, green: 0.31, blue: 0.85, alpha: 1)
let y = h - 200.0
let shaft = NSBezierPath()
shaft.move(to: NSPoint(x: 262, y: y))
shaft.line(to: NSPoint(x: 384, y: y))
shaft.lineWidth = 6
shaft.lineCapStyle = .round
accent.setStroke()
shaft.stroke()
let head = NSBezierPath()
head.move(to: NSPoint(x: 400, y: y))
head.line(to: NSPoint(x: 378, y: y + 15))
head.line(to: NSPoint(x: 378, y: y - 15))
head.close()
accent.setFill()
head.fill()

text("First launch on another Mac: right-click BWatch → Open, then Open again.", size: 11, weight: .regular,
     color: ink.withAlphaComponent(0.55), y: 22)

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
