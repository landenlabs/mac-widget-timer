// Copyright (c) 2026 LanDen Labs - Dennis Lang
// Regenerates Packaging/AppIcon.icns:  swift Packaging/make_icon.swift
import AppKit

let size: CGFloat = 1024
let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
    // Rounded-square background, dark Catppuccin gradient.
    let inset = rect.insetBy(dx: 100, dy: 100)
    let bg = NSBezierPath(roundedRect: inset, xRadius: 185, yRadius: 185)
    NSGradient(colors: [NSColor(srgbRed: 0.19, green: 0.20, blue: 0.27, alpha: 1),
                        NSColor(srgbRed: 0.07, green: 0.07, blue: 0.11, alpha: 1)])!
        .draw(in: bg, angle: -90)
    NSColor(white: 1, alpha: 0.12).setStroke()
    bg.lineWidth = 6
    bg.stroke()

    // Progress ring (two-thirds elapsed).
    let center = NSPoint(x: rect.midX, y: rect.midY - 20)
    let radius: CGFloat = 270
    let track = NSBezierPath()
    track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
    track.lineWidth = 46
    NSColor(white: 1, alpha: 0.10).setStroke()
    track.stroke()
    let arc = NSBezierPath()
    arc.appendArc(withCenter: center, radius: radius, startAngle: 90, endAngle: 90 - 240, clockwise: true)
    arc.lineWidth = 46
    arc.lineCapStyle = .round
    NSColor(srgbRed: 0.65, green: 0.89, blue: 0.63, alpha: 1).setStroke()   // #A6E3A1
    arc.stroke()

    // Crown button on top.
    let crown = NSBezierPath(roundedRect: NSRect(x: center.x - 45, y: center.y + radius + 40, width: 90, height: 60),
                             xRadius: 14, yRadius: 14)
    NSColor(srgbRed: 0.98, green: 0.70, blue: 0.53, alpha: 1).setFill()     // #FAB387
    crown.fill()

    // Hand.
    let hand = NSBezierPath()
    hand.move(to: center)
    hand.line(to: NSPoint(x: center.x + 150, y: center.y + 150))
    hand.lineWidth = 34
    hand.lineCapStyle = .round
    NSColor(srgbRed: 0.98, green: 0.89, blue: 0.69, alpha: 1).setStroke()   // #F9E2AF
    hand.stroke()
    NSColor.white.setFill()
    NSBezierPath(ovalIn: NSRect(x: center.x - 30, y: center.y - 30, width: 60, height: 60)).fill()
    return true
}

let fm = FileManager.default
let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? fm.removeItem(at: iconset)
try! fm.createDirectory(at: iconset, withIntermediateDirectories: true)

for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = base * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
        NSGraphicsContext.restoreGraphicsState()
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try! rep.representation(using: .png, properties: [:])!.write(to: iconset.appendingPathComponent(name))
    }
}

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Packaging/AppIcon.icns")
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", out.path]
try! p.run()
p.waitUntilExit()
print(p.terminationStatus == 0 ? "Wrote \(out.path)" : "iconutil failed")
