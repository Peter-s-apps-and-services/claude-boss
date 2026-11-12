// Renders the app icon: a brutalist paper tile with a hard ink shadow and the
// 3x3 work matrix, one cell red ("needs you"). Run via scripts/bundle.sh.
import AppKit

let out = CommandLine.arguments[1]
let size: CGFloat = 1024
let paper = NSColor(srgbRed: 0xFA / 255, green: 0xF9 / 255, blue: 0xF5 / 255, alpha: 1)
let ink = NSColor(srgbRed: 0x14 / 255, green: 0x14 / 255, blue: 0x13 / 255, alpha: 1)
let red = NSColor(srgbRed: 0xD7 / 255, green: 0x26 / 255, blue: 0x1E / 255, alpha: 1)

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

// Apple's icon grid: ~824pt body inside the 1024 canvas.
let body = NSRect(x: 100, y: 120, width: 800, height: 800)
let shadow = body.offsetBy(dx: 28, dy: -28)
let radius: CGFloat = 150

ink.setFill()
NSBezierPath(roundedRect: shadow, xRadius: radius, yRadius: radius).fill()
let tile = NSBezierPath(roundedRect: body, xRadius: radius, yRadius: radius)
paper.setFill()
tile.fill()

// 3x3 matrix inside the tile.
let line: CGFloat = 26
let grid = body.insetBy(dx: 150, dy: 150)
let cell = grid.width / 3
red.setFill()
// Top-right cell: the one that needs you.
NSRect(x: grid.minX + 2 * cell, y: grid.minY + 2 * cell, width: cell, height: cell).fill()
ink.setFill()
for i in 0...3 {
    let o = CGFloat(i) * cell
    NSRect(x: grid.minX + o - line / 2, y: grid.minY - line / 2, width: line, height: grid.height + line).fill()
    NSRect(x: grid.minX - line / 2, y: grid.minY + o - line / 2, width: grid.width + line, height: line).fill()
}

// Thick border last so it sits on top.
ink.setStroke()
tile.lineWidth = 34
tile.stroke()

NSGraphicsContext.current = nil
let png = rep.representation(using: .png, properties: [:])!
try! png.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
