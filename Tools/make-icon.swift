import AppKit
import CoreGraphics
import Foundation

// MacOverseas (Mac外区伴侣) — Flat Tangerine & Cream Switch Icon
// Colors: #FF6A2B (background & knob), #FFF6EE (capsule track), #FFFFFF (checkmark)
func makeSquirclePath() -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: 388, y: 100))
    p.addLine(to: CGPoint(x: 636, y: 100))
    p.addCurve(to: CGPoint(x: 832, y: 124.65), control1: CGPoint(x: 749.65, y: 100), control2: CGPoint(x: 789.30, y: 100))
    p.addCurve(to: CGPoint(x: 899.35, y: 192), control1: CGPoint(x: 859.97, y: 140.80), control2: CGPoint(x: 883.20, y: 164.03))
    p.addCurve(to: CGPoint(x: 924, y: 388), control1: CGPoint(x: 924, y: 234.70), control2: CGPoint(x: 924, y: 274.35))
    p.addLine(to: CGPoint(x: 924, y: 636))
    p.addCurve(to: CGPoint(x: 899.35, y: 832), control1: CGPoint(x: 924, y: 749.65), control2: CGPoint(x: 924, y: 789.30))
    p.addCurve(to: CGPoint(x: 832, y: 899.35), control1: CGPoint(x: 883.20, y: 859.97), control2: CGPoint(x: 859.97, y: 883.20))
    p.addCurve(to: CGPoint(x: 636, y: 924), control1: CGPoint(x: 789.30, y: 924), control2: CGPoint(x: 749.65, y: 924))
    p.addLine(to: CGPoint(x: 388, y: 924))
    p.addCurve(to: CGPoint(x: 192, y: 899.35), control1: CGPoint(x: 274.35, y: 924), control2: CGPoint(x: 234.70, y: 924))
    p.addCurve(to: CGPoint(x: 124.65, y: 832), control1: CGPoint(x: 164.03, y: 883.20), control2: CGPoint(x: 140.80, y: 859.97))
    p.addCurve(to: CGPoint(x: 100, y: 636), control1: CGPoint(x: 100, y: 789.30), control2: CGPoint(x: 100, y: 749.65))
    p.addLine(to: CGPoint(x: 100, y: 388))
    p.addCurve(to: CGPoint(x: 124.65, y: 192), control1: CGPoint(x: 100, y: 274.35), control2: CGPoint(x: 100, y: 234.70))
    p.addCurve(to: CGPoint(x: 192, y: 124.65), control1: CGPoint(x: 140.80, y: 164.03), control2: CGPoint(x: 164.03, y: 140.80))
    p.addCurve(to: CGPoint(x: 388, y: 100), control1: CGPoint(x: 234.70, y: 100), control2: CGPoint(x: 274.35, y: 100))
    p.closeSubpath()
    return p
}

func renderIcon(size: Int) -> Data {
    let s = CGFloat(size)
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: size * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.interpolationQuality = .high
    ctx.setShouldAntialias(true)
    ctx.setAllowsAntialiasing(true)

    // Map 0..1024 top-left SVG coordinates into CoreGraphics canvas
    ctx.translateBy(x: 0, y: s)
    ctx.scaleBy(x: s / 1024.0, y: -s / 1024.0)

    let tangerine = CGColor(colorSpace: colorSpace, components: [255.0/255.0, 106.0/255.0, 43.0/255.0, 1.0])!
    let cream = CGColor(colorSpace: colorSpace, components: [255.0/255.0, 246.0/255.0, 238.0/255.0, 1.0])!
    let pureWhite = CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 1.0])!

    // Continuous-curve macOS squircle background
    ctx.addPath(makeSquirclePath())
    ctx.setFillColor(tangerine)
    ctx.fillPath()

    // Diagonal toggle capsule rotated -38 deg around (512, 512)
    ctx.saveGState()
    ctx.translateBy(x: 512, y: 512)
    ctx.rotate(by: -38.0 * .pi / 180.0)
    ctx.translateBy(x: -512, y: -512)

    let capsule = CGPath(roundedRect: CGRect(x: 200, y: 336, width: 624, height: 352), cornerWidth: 176, cornerHeight: 176, transform: nil)
    ctx.addPath(capsule)
    ctx.setFillColor(cream)
    ctx.fillPath()

    // Circular knob cutout
    ctx.setFillColor(tangerine)
    ctx.fillEllipse(in: CGRect(x: 648 - 139, y: 512 - 139, width: 278, height: 278))

    // Upright checkmark rotated +38 deg around knob center (648, 512)
    ctx.saveGState()
    ctx.translateBy(x: 648, y: 512)
    ctx.rotate(by: 38.0 * .pi / 180.0)
    ctx.translateBy(x: -648, y: -512)

    let check = CGMutablePath()
    check.move(to: CGPoint(x: 546, y: 515))
    check.addLine(to: CGPoint(x: 585, y: 476))
    check.addLine(to: CGPoint(x: 629, y: 520))
    check.addLine(to: CGPoint(x: 717, y: 432))
    check.addLine(to: CGPoint(x: 756, y: 471))
    check.addLine(to: CGPoint(x: 629, y: 598))
    check.closeSubpath()
    ctx.addPath(check)
    ctx.setFillColor(pureWhite)
    ctx.fillPath()

    ctx.restoreGState()
    ctx.restoreGState()

    let image = ctx.makeImage()!
    let rep = NSBitmapImageRep(cgImage: image)
    return rep.representation(using: .png, properties: [:])!
}

let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.icns"
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("MacOverseas-\(UUID().uuidString).iconset", isDirectory: true)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
]
for (name, px) in specs {
    try renderIcon(size: px).write(to: iconset.appendingPathComponent(name))
}

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", iconset.path, "-o", outPath]
try proc.run()
proc.waitUntilExit()
guard proc.terminationStatus == 0 else { exit(1) }
print("Generated icon:", outPath)
