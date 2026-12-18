#!/usr/bin/env swift
import AppKit
import Foundation

/// Generates a clean, original 1024px macOS icon (.icns) using CoreGraphics.
let scriptPath = CommandLine.arguments[0]
let repoRoot = URL(fileURLWithPath: scriptPath).deletingLastPathComponent().deletingLastPathComponent()
let outIcns = repoRoot.appendingPathComponent("WalAsri/Resources/AppIcon.icns")

func renderIcon(size: Int) -> NSImage {
    let s = CGFloat(size)
    let image = NSImage(size: NSSize(width: s, height: s))
    image.lockFocus()
    guard let ctx = NSGraphicsContext.current?.cgContext else {
        image.unlockFocus()
        return image
    }

    // macOS icon safe inset (~10% padding) + squircle-like rounded rect
    let inset = s * 0.09
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = rect.width * 0.225
    let bgPath = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()

    // Calm dusk gradient (deep indigo to warm twilight teal)
    let colors = [
        NSColor(srgbRed: 0.11, green: 0.16, blue: 0.34, alpha: 1).cgColor,
        NSColor(srgbRed: 0.14, green: 0.30, blue: 0.42, alpha: 1).cgColor
    ] as CFArray
    if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
        ctx.drawLinearGradient(
            grad,
            start: CGPoint(x: rect.minX, y: rect.maxY),
            end: CGPoint(x: rect.maxX, y: rect.minY),
            options: []
        )
    }

    // Subtle warm focus ring
    let center = CGPoint(x: s / 2, y: s / 2)
    let ringR = rect.width * 0.33
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.18).cgColor)
    ctx.setLineWidth(s * 0.042)
    ctx.addArc(center: center, radius: ringR, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    ctx.strokePath()

    ctx.setStrokeColor(NSColor(srgbRed: 0.99, green: 0.72, blue: 0.36, alpha: 1).cgColor)
    ctx.setLineCap(.round)
    ctx.setLineWidth(s * 0.042)
    ctx.addArc(center: center, radius: ringR, startAngle: .pi * 0.5, endAngle: -.pi * 0.85, clockwise: true)
    ctx.strokePath()

    // Crescent inside ring
    let moonR = rect.width * 0.165
    let moonCenter = CGPoint(x: center.x - s * 0.01, y: center.y)
    let cutoutCenter = CGPoint(x: moonCenter.x + moonR * 0.46, y: moonCenter.y + moonR * 0.18)

    ctx.saveGState()
    let moonPath = CGMutablePath()
    moonPath.addArc(center: moonCenter, radius: moonR, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    ctx.addPath(moonPath)
    ctx.setFillColor(NSColor(srgbRed: 1.0, green: 0.94, blue: 0.82, alpha: 1).cgColor)
    ctx.fillPath()

    ctx.setBlendMode(.destinationOut)
    ctx.addArc(center: cutoutCenter, radius: moonR * 0.82, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    ctx.fillPath()
    ctx.restoreGState()

    // Re-fill backdrop behind cutout so only the crescent shape sits over the gradient
    ctx.restoreGState()

    // Redraw cleanly using even-odd clipping for crisp crescent without punching through gradient
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()
    if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
        ctx.drawLinearGradient(
            grad,
            start: CGPoint(x: rect.minX, y: rect.maxY),
            end: CGPoint(x: rect.maxX, y: rect.minY),
            options: []
        )
    }

    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.18).cgColor)
    ctx.setLineWidth(s * 0.042)
    ctx.addArc(center: center, radius: ringR, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    ctx.strokePath()

    ctx.setStrokeColor(NSColor(srgbRed: 0.99, green: 0.72, blue: 0.36, alpha: 1).cgColor)
    ctx.setLineCap(.round)
    ctx.setLineWidth(s * 0.042)
    ctx.addArc(center: center, radius: ringR, startAngle: .pi * 0.5, endAngle: -.pi * 0.85, clockwise: true)
    ctx.strokePath()

    // Draw crescent in offscreen transparency layer so destinationOut only punches the moon itself
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    ctx.setFillColor(NSColor(srgbRed: 1.0, green: 0.95, blue: 0.84, alpha: 1).cgColor)
    ctx.addArc(center: moonCenter, radius: moonR, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    ctx.fillPath()
    ctx.setBlendMode(.destinationOut)
    ctx.addArc(center: cutoutCenter, radius: moonR * 0.80, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    ctx.fillPath()
    ctx.endTransparencyLayer()

    ctx.restoreGState()
    image.unlockFocus()
    return image
}

let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("WalAsriIcon-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: tmpDir) }

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for (filename, px) in specs {
    let img = renderIcon(size: px)
    if let tiff = img.tiffRepresentation,
       let rep = NSBitmapImageRep(data: tiff),
       let png = rep.representation(using: .png, properties: [:]) {
        try png.write(to: tmpDir.appendingPathComponent(filename))
    }
}

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", tmpDir.path, "-o", outIcns.path]
try proc.run()
proc.waitUntilExit()
if proc.terminationStatus != 0 {
    fputs("iconutil failed with status \(proc.terminationStatus)\n", stderr)
    exit(1)
}
print("Generated \(outIcns.path)")
