// Usage: swift scripts/make-icon-home.swift <in.png> <out.png>
// Claude Boss Home's icon: the work icon with its red tile turned blue (hue shift; the rest is grey).
import AppKit
import CoreImage
let a = CommandLine.arguments
guard a.count == 3, let img = CIImage(contentsOf: URL(fileURLWithPath: a[1])) else { fatalError("usage: <in.png> <out.png>") }
let f = CIFilter(name: "CIHueAdjust")!
f.setValue(img, forKey: kCIInputImageKey)
f.setValue(3.75, forKey: kCIInputAngleKey)   // red (~5°) -> blue (~220°)
let rep = NSBitmapImageRep(ciImage: f.outputImage!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
