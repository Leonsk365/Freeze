import AppKit
import CoreGraphics

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate_icon.swift <output_icns_path>\n", stderr)
    exit(1)
}

let outputIcnsPath = CommandLine.arguments[1]
let outputURL = URL(fileURLWithPath: outputIcnsPath)
let containerDir = FileManager.default.temporaryDirectory.appendingPathComponent("FreezeIcon_\(ProcessInfo.processInfo.processIdentifier)")
let tempDir = containerDir.appendingPathComponent("Freeze.iconset")
try? FileManager.default.removeItem(at: containerDir)
try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

func renderIcon(pixelSize: Int) -> CGImage? {
    let size = CGFloat(pixelSize)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsCtx

    // macOS squircle inset
    let inset = size * 0.08
    let iconRect = NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let radius = iconRect.width * 0.225
    let squircle = NSBezierPath(roundedRect: iconRect, xRadius: radius, yRadius: radius)

    // Soft macOS icon drop shadow
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -size * 0.018),
        blur: size * 0.036,
        color: NSColor(white: 0, alpha: 0.22).cgColor
    )
    NSColor.white.setFill()
    squircle.fill()
    ctx.restoreGState()

    // Crisp ice-white / cool slate gradient matching Freeze & clean scissors reference
    ctx.saveGState()
    squircle.addClip()
    let gradient = NSGradient(
        starting: NSColor(srgbRed: 0.992, green: 0.996, blue: 1.000, alpha: 1.0),
        ending: NSColor(srgbRed: 0.906, green: 0.933, blue: 0.961, alpha: 1.0)
    )
    gradient?.draw(in: squircle, angle: -90)
    ctx.restoreGState()

    // Subtle crisp border for light-on-light contrast
    NSColor(srgbRed: 0.15, green: 0.18, blue: 0.22, alpha: 0.10).setStroke()
    squircle.lineWidth = max(1, size * 0.012)
    squircle.stroke()

    // High-resolution crisp charcoal vertical scissors centered inside the squircle
    let scissorBoxSide = iconRect.width * 0.72
    let originX = iconRect.midX - scissorBoxSide * 0.5
    let originY = iconRect.midY - scissorBoxSide * 0.52

    func p(_ nx: CGFloat, _ ny: CGFloat) -> CGPoint {
        CGPoint(x: originX + nx * scissorBoxSide, y: originY + ny * scissorBoxSide)
    }

    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -size * 0.010),
        blur: size * 0.018,
        color: NSColor(white: 0, alpha: 0.14).cgColor
    )
    ctx.setStrokeColor(NSColor(srgbRed: 0.157, green: 0.173, blue: 0.196, alpha: 1.0).cgColor)
    ctx.setLineWidth(max(1.5, scissorBoxSide * 0.088))
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)

    // Left tilted oval loop
    ctx.saveGState()
    let leftCenter = p(0.345, 0.285)
    ctx.translateBy(x: leftCenter.x, y: leftCenter.y)
    ctx.rotate(by: -26.0 * .pi / 180.0)
    ctx.strokeEllipse(in: CGRect(
        x: -0.105 * scissorBoxSide,
        y: -0.155 * scissorBoxSide,
        width: 0.21 * scissorBoxSide,
        height: 0.31 * scissorBoxSide
    ))
    ctx.restoreGState()

    // Right tilted oval loop
    ctx.saveGState()
    let rightCenter = p(0.655, 0.285)
    ctx.translateBy(x: rightCenter.x, y: rightCenter.y)
    ctx.rotate(by: 26.0 * .pi / 180.0)
    ctx.strokeEllipse(in: CGRect(
        x: -0.105 * scissorBoxSide,
        y: -0.155 * scissorBoxSide,
        width: 0.21 * scissorBoxSide,
        height: 0.31 * scissorBoxSide
    ))
    ctx.restoreGState()

    // Continuous left blade (right handle -> pivot -> top-left)
    ctx.beginPath()
    ctx.move(to: p(0.575, 0.425))
    ctx.addLine(to: p(0.355, 0.845))
    ctx.strokePath()

    // Right blade with clean overlap gap above pivot (left handle -> pivot, gap -> top-right)
    ctx.beginPath()
    ctx.move(to: p(0.425, 0.425))
    ctx.addLine(to: p(0.505, 0.560))
    ctx.move(to: p(0.575, 0.690))
    ctx.addLine(to: p(0.645, 0.845))
    ctx.strokePath()

    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return ctx.makeImage()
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
    guard let img = renderIcon(pixelSize: px) else {
        fputs("Failed to render \(filename)\n", stderr)
        exit(1)
    }
    let rep = NSBitmapImageRep(cgImage: img)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        fputs("Failed to encode PNG \(filename)\n", stderr)
        exit(1)
    }
    try png.write(to: tempDir.appendingPathComponent(filename))
}

let parentDir = outputURL.deletingLastPathComponent()
try FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", tempDir.path, "-o", outputURL.path]
try proc.run()
proc.waitUntilExit()
try? FileManager.default.removeItem(at: containerDir)

if proc.terminationStatus != 0 {
    fputs("iconutil failed with status \(proc.terminationStatus)\n", stderr)
    exit(proc.terminationStatus)
}
