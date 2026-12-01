#!/usr/bin/env swift
import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate_icon.swift <output.icns> [--png <output.png>]\n", stderr)
    exit(1)
}

let outputIcnsPath = CommandLine.arguments[1]
var outputPngPath: String?
if CommandLine.arguments.count >= 4 && CommandLine.arguments[2] == "--png" {
    outputPngPath = CommandLine.arguments[3]
}
let fm = FileManager.default
let tempIconsetURL = fm.temporaryDirectory.appendingPathComponent("VideoCompactor-\(UUID().uuidString).iconset", isDirectory: true)
try fm.createDirectory(at: tempIconsetURL, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: tempIconsetURL) }

func renderIcon(size: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: size, height: size)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let rect = NSRect(x: 0, y: 0, width: size, height: size)
    let s = CGFloat(size)

    // macOS squircle-like rounded rect
    let inset = s * 0.08
    let cardRect = rect.insetBy(dx: inset, dy: inset)
    let radius = s * 0.20
    let path = NSBezierPath(roundedRect: cardRect, xRadius: radius, yRadius: radius)

    let gradient = NSGradient(colors: [
        NSColor(calibratedRed: 0.08, green: 0.14, blue: 0.28, alpha: 1.0),
        NSColor(calibratedRed: 0.05, green: 0.36, blue: 0.56, alpha: 1.0),
        NSColor(calibratedRed: 0.09, green: 0.52, blue: 0.54, alpha: 1.0)
    ])!
    gradient.draw(in: path, angle: -45)

    // Subtle inner highlight border
    NSColor.white.withAlphaComponent(0.22).setStroke()
    path.lineWidth = max(1.0, s * 0.012)
    path.stroke()

    // Film frame outline
    let frameW = s * 0.48
    let frameH = s * 0.34
    let frameRect = NSRect(x: (s - frameW) / 2, y: (s - frameH) / 2, width: frameW, height: frameH)
    let framePath = NSBezierPath(roundedRect: frameRect, xRadius: s * 0.04, yRadius: s * 0.04)
    NSColor.white.withAlphaComponent(0.92).setStroke()
    framePath.lineWidth = max(1.5, s * 0.032)
    framePath.stroke()

    // Play triangle inside frame
    let tri = NSBezierPath()
    let cx = s * 0.505
    let cy = s * 0.5
    let r = s * 0.085
    tri.move(to: NSPoint(x: cx - r * 0.55, y: cy - r * 0.78))
    tri.line(to: NSPoint(x: cx - r * 0.55, y: cy + r * 0.78))
    tri.line(to: NSPoint(x: cx + r * 0.85, y: cy))
    tri.close()
    NSColor.white.withAlphaComponent(0.95).setFill()
    tri.fill()

    // Inward compression arrows (left & right)
    func drawArrow(fromX: CGFloat, toX: CGFloat, y: CGFloat) {
        let arrow = NSBezierPath()
        let headSize = s * 0.042
        let dir: CGFloat = toX > fromX ? 1 : -1
        arrow.move(to: NSPoint(x: fromX, y: y))
        arrow.line(to: NSPoint(x: toX, y: y))
        arrow.move(to: NSPoint(x: toX - dir * headSize, y: y + headSize * 0.75))
        arrow.line(to: NSPoint(x: toX, y: y))
        arrow.line(to: NSPoint(x: toX - dir * headSize, y: y - headSize * 0.75))
        arrow.lineWidth = max(1.5, s * 0.028)
        arrow.lineCapStyle = .round
        arrow.lineJoinStyle = .round
        NSColor(calibratedRed: 0.45, green: 0.96, blue: 0.76, alpha: 1.0).setStroke()
        arrow.stroke()
    }

    drawArrow(fromX: s * 0.14, toX: s * 0.23, y: s * 0.5)
    drawArrow(fromX: s * 0.86, toX: s * 0.77, y: s * 0.5)

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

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
    ("icon_512x512@2x.png", 1024)
]

for (filename, px) in specs {
    let rep = renderIcon(size: px)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        fatalError("Failed to generate PNG for \(filename)")
    }
    try png.write(to: tempIconsetURL.appendingPathComponent(filename))
}

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", tempIconsetURL.path, "-o", outputIcnsPath]
try proc.run()
proc.waitUntilExit()
if proc.terminationStatus != 0 {
    exit(proc.terminationStatus)
}

if let outputPngPath {
    let pngURL = URL(fileURLWithPath: outputPngPath)
    try fm.createDirectory(at: pngURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    let rep = renderIcon(size: 512)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        fatalError("Failed to generate 512x512 PNG")
    }
    try png.write(to: pngURL)
}
