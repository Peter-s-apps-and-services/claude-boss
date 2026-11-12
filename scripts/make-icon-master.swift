// Crops the generated concept PNG to its tile, masks it to a Big Sur squircle
// (824 body in a 1024 transparent canvas, no shadow) and writes master PNG.
// Usage: swift make-icon-master.swift in.png out.png
import AppKit
let a = CommandLine.arguments
let src = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: a[1])))!
let w = src.pixelsWide, h = src.pixelsHigh
func isTile(_ x: Int, _ y: Int) -> Bool {
  let c = src.colorAt(x: x, y: y)!.usingColorSpace(.deviceRGB)!
  return (1 - min(c.redComponent, c.greenComponent, c.blueComponent)) > 0.35
}
var minX = w, maxX = 0, minY = h, maxY = 0
for y in stride(from: 0, to: h, by: 2) {
  var n = 0; for x in stride(from: 0, to: w, by: 2) where isTile(x, y) { n += 1 }
  if n > w / 2 / 5 { minY = min(minY, y); maxY = max(maxY, y) }
}
for x in stride(from: 0, to: w, by: 2) {
  var n = 0; for y in stride(from: 0, to: h, by: 2) where isTile(x, y) { n += 1 }
  if n > h / 2 / 5 { minX = min(minX, x); maxX = max(maxX, x) }
}
let side = min(maxX - minX, maxY - minY)
let inset = Int(Double(side) * 0.02)
let crop = CGRect(x: minX + inset, y: minY + inset, width: side - 2 * inset, height: side - 2 * inset)
let cg = src.cgImage!.cropping(to: crop)!
let ctx = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.interpolationQuality = .high
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
ctx.addPath(CGPath(roundedRect: body, cornerWidth: 190, cornerHeight: 190, transform: nil))
ctx.clip()
ctx.draw(cg, in: body)
let out = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! out.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
print("tile \(minX),\(minY) side \(side)")
