import AppKit

// Renders the TwinDesk icon into an .iconset directory: two panes (Code, Learn) joined by a one-way arrow.
let output = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

let indigo = NSColor(srgbRed: 0.31, green: 0.27, blue: 0.90, alpha: 1)
let teal = NSColor(srgbRed: 0.05, green: 0.66, blue: 0.62, alpha: 1)

func draw() {
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGradient(starting: indigo, ending: teal)!.draw(in: tile, angle: -40)
    NSGraphicsContext.saveGraphicsState()
    tile.addClip()
    NSGradient(starting: NSColor.white.withAlphaComponent(0.22), ending: NSColor.white.withAlphaComponent(0))!
        .draw(in: NSRect(x: 100, y: 512, width: 824, height: 412), angle: -90)
    NSGraphicsContext.restoreGraphicsState()

    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.22)
    shadow.shadowBlurRadius = 28
    shadow.shadowOffset = NSSize(width: 0, height: -10)

    for (x, alpha) in [(208.0, 1.0), (536.0, 0.93)] {
        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        NSColor.white.withAlphaComponent(alpha).setFill()
        NSBezierPath(roundedRect: NSRect(x: x, y: 282, width: 280, height: 460), xRadius: 52, yRadius: 52).fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    func stroke(_ points: [NSPoint], _ color: NSColor, _ width: CGFloat) {
        let path = NSBezierPath()
        path.move(to: points[0])
        points.dropFirst().forEach { path.line(to: $0) }
        path.lineWidth = width
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        color.setStroke()
        path.stroke()
    }

    stroke([NSPoint(x: 318, y: 572), NSPoint(x: 266, y: 512), NSPoint(x: 318, y: 452)], indigo, 30)
    stroke([NSPoint(x: 378, y: 572), NSPoint(x: 430, y: 512), NSPoint(x: 378, y: 452)], indigo, 30)
    stroke([NSPoint(x: 358, y: 598), NSPoint(x: 338, y: 426)], indigo.withAlphaComponent(0.75), 24)

    for (y, width) in [(612.0, 168.0), (552.0, 132.0), (492.0, 168.0), (432.0, 96.0)] {
        stroke([NSPoint(x: 590, y: y), NSPoint(x: 590 + width, y: y)], teal, 26)
    }

    let badge = NSRect(x: 437, y: 437, width: 150, height: 150)
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    NSColor.white.setFill()
    NSBezierPath(ovalIn: badge).fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: indigo, ending: teal)!.draw(in: NSBezierPath(ovalIn: badge.insetBy(dx: 14, dy: 14)), angle: 0)
    stroke([NSPoint(x: 476, y: 512), NSPoint(x: 546, y: 512)], .white, 20)
    stroke([NSPoint(x: 518, y: 543), NSPoint(x: 549, y: 512), NSPoint(x: 518, y: 481)], .white, 20)
}

for (points, scales) in [(16, [1, 2]), (32, [1, 2]), (128, [1, 2]), (256, [1, 2]), (512, [1, 2])] {
    for scale in scales {
        let pixels = points * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current!.imageInterpolation = .high
        NSGraphicsContext.current!.cgContext.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
        draw()
        NSGraphicsContext.restoreGraphicsState()
        let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
        try rep.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(name))
    }
}
