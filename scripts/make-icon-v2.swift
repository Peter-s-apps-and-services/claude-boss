// Redraws the original app icon (white squircle, 3x3 grid, red top-right tile) so it reads on a light Dock:
// Apple's 824/1024 squircle, ~3.5% black outline, grid filling ~77% of the squircle, soft drop shadow.
// Usage: swift make-icon-v2.swift out.png
import AppKit
let paper = CGColor(srgbRed: 0xFA / 255, green: 0xF9 / 255, blue: 0xF5 / 255, alpha: 1)
let ink = CGColor(srgbRed: 0x14 / 255, green: 0x14 / 255, blue: 0x13 / 255, alpha: 1)
let red = CGColor(srgbRed: 0xD7 / 255, green: 0x26 / 255, blue: 0x1E / 255, alpha: 1)
let ctx = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let body = CGRect(x: 100, y: 100, width: 824, height: 824), radius: CGFloat = 190
let outline: CGFloat = 36                       // 3.5% of 1024
// Outline squircle with the soft shadow, then the paper inside it.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 28, color: CGColor(gray: 0, alpha: 0.4))
ctx.setFillColor(ink)
ctx.addPath(CGPath(roundedRect: body, cornerWidth: radius, cornerHeight: radius, transform: nil)); ctx.fillPath()
ctx.restoreGState()
let inner = body.insetBy(dx: outline, dy: outline)
ctx.setFillColor(paper)
ctx.addPath(CGPath(roundedRect: inner, cornerWidth: radius - outline, cornerHeight: radius - outline, transform: nil)); ctx.fillPath()
// Grid: 636 square (77% of 824), 30 px lines, 172 px cells, centered.
let line: CGFloat = 30, cell: CGFloat = 172, side = 3 * cell + 4 * line
let g = CGRect(x: 512 - side / 2, y: 512 - side / 2, width: side, height: side)
ctx.setFillColor(red)
ctx.fill(CGRect(x: g.minX + line + 2 * (cell + line), y: g.minY + line + 2 * (cell + line), width: cell, height: cell))
ctx.setFillColor(ink)
for i in 0...3 {
  let o = CGFloat(i) * (cell + line)
  ctx.fill(CGRect(x: g.minX + o, y: g.minY, width: line, height: side))
  ctx.fill(CGRect(x: g.minX, y: g.minY + o, width: side, height: line))
}
let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
