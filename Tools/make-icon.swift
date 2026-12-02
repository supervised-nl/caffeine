// Renders the Caffeine app icon (a steaming cup on a coffee-coloured squircle)
// into an .iconset folder. build.sh turns that into AppIcon.icns with iconutil.
//
// Usage: swift Tools/make-icon.swift <output.iconset>

import AppKit

let canvas: CGFloat = 1024

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha)
}

let cream = color(0xFFF3E0)

/// SF Symbol, tinted in a single colour.
func symbol(_ name: String, pointSize: CGFloat, tint: NSColor) -> NSImage {
    let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
    let base = NSImage(systemSymbolName: name, accessibilityDescription: nil)!
        .withSymbolConfiguration(config)!
    let tinted = NSImage(size: base.size)
    tinted.lockFocus()
    base.draw(at: .zero, from: .zero, operation: .sourceOver, fraction: 1)
    tint.set()
    NSRect(origin: .zero, size: base.size).fill(using: .sourceAtop)
    tinted.unlockFocus()
    return tinted
}

func drawIcon() {
    // Apple's macOS icon grid: 824pt body centred on a 1024pt canvas.
    let body = NSRect(x: 100, y: 100, width: 824, height: 824)
    let shape = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)

    // Soft drop shadow under the tile.
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
    shadow.shadowOffset = NSSize(width: 0, height: -12)
    shadow.shadowBlurRadius = 28
    shadow.set()
    color(0x5A3420).setFill()
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()

    // Warm caramel → espresso gradient.
    NSGraphicsContext.saveGraphicsState()
    shape.addClip()
    NSGradient(colors: [color(0xE2A564), color(0xB96F38), color(0x5E3521)],
               atLocations: [0, 0.5, 1],
               colorSpace: .sRGB)!.draw(in: body, angle: -90)

    // Subtle glossy highlight across the top.
    let gloss = NSBezierPath(ovalIn: NSRect(x: -60, y: 620, width: 1144, height: 520))
    NSGradient(colors: [NSColor.white.withAlphaComponent(0.20), NSColor.white.withAlphaComponent(0)])!
        .draw(in: gloss, angle: -90)

    // Cup and saucer with a gentle shadow.
    let cup = symbol("cup.and.saucer.fill", pointSize: 400, tint: cream)
    let cupRect = NSRect(x: (canvas - cup.size.width) / 2 + 10,
                         y: 205,
                         width: cup.size.width,
                         height: cup.size.height)
    let cupShadow = NSShadow()
    cupShadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
    cupShadow.shadowOffset = NSSize(width: 0, height: -10)
    cupShadow.shadowBlurRadius = 18
    NSGraphicsContext.saveGraphicsState()
    cupShadow.set()
    cup.draw(in: cupRect)
    NSGraphicsContext.restoreGraphicsState()

    // Three wisps of steam rising from the cup.
    let steamBase = cupRect.maxY + 12
    for (i, dx) in [-95.0, 0.0, 95.0].enumerated() {
        let x = canvas / 2 + dx - 25
        let height: CGFloat = i == 1 ? 190 : 150
        let path = NSBezierPath()
        path.move(to: NSPoint(x: x, y: steamBase))
        path.curve(to: NSPoint(x: x, y: steamBase + height),
                   controlPoint1: NSPoint(x: x + 55, y: steamBase + height * 0.33),
                   controlPoint2: NSPoint(x: x - 55, y: steamBase + height * 0.66))
        path.lineWidth = 34
        path.lineCapStyle = .round
        cream.withAlphaComponent(i == 1 ? 0.85 : 0.65).setStroke()
        path.stroke()
    }
    NSGraphicsContext.restoreGraphicsState()
}

func png(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: canvas, height: canvas) // draw in 1024pt space, scaled to `pixels`
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    drawIcon()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let outDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset")
try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

for size in [16, 32, 128, 256, 512] {
    try png(pixels: size).write(to: outDir.appendingPathComponent("icon_\(size)x\(size).png"))
    try png(pixels: size * 2).write(to: outDir.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
