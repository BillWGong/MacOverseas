import AppKit
import CoreGraphics
import Foundation

// MacOverseas (Mac解锁助手) — "01-Opal" Liquid Glass Unlock App Icon
// Source of truth: Tools/AppIcon.svg (hand-written vector, uses gradients + blur filters).
// Master raster:   Tools/AppIcon-1024.png (1024×1024 transparent render of the SVG).
// This script downsamples the master PNG into every macOS iconset size and packs AppIcon.icns.
// Usage: swift Tools/make-icon.swift [out.icns] [master.png]

let toolsDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.icns"
let masterPath = CommandLine.arguments.count > 2
    ? CommandLine.arguments[2]
    : toolsDir.appendingPathComponent("AppIcon-1024.png").path

guard let master = NSImage(contentsOfFile: masterPath),
      let masterCG = master.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    FileHandle.standardError.write("Cannot load master icon: \(masterPath)\n".data(using: .utf8)!)
    exit(1)
}

func renderIcon(size: Int) -> Data {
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
    ctx.draw(masterCG, in: CGRect(x: 0, y: 0, width: size, height: size))
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    return rep.representation(using: .png, properties: [:])!
}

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
