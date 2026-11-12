// Preview sheet: icons 0-4 at 128/64/32/16 on light and dark. Usage: swift make-icon-preview.swift out.png master0..4.png
import AppKit
let a = CommandLine.arguments
let ims = (2..<a.count).map { NSImage(contentsOfFile: a[$0])! }
let W = ims.count * 280 + 40, H = 2 * 160 + 20
let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
NSGraphicsContext.current!.imageInterpolation = .high
for (row, bg) in [NSColor(white: 0.93, alpha: 1), NSColor(white: 0.14, alpha: 1)].enumerated() {
  bg.setFill(); NSRect(x: 0, y: row * 170 + 10, width: W, height: 170).fill()
  for (i, im) in ims.enumerated() {
    var x = 20 + i * 280
    for s in [128, 64, 32, 16] {
      im.draw(in: NSRect(x: x, y: row * 170 + 10 + 20, width: s, height: s)); x += s + 12
    }
  }
}
NSGraphicsContext.restoreGraphicsState()
try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[1]))
