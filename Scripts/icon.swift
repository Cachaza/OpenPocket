import AppKit

// Standard macOS iconset point sizes, each with a Retina representation.
// Vector artwork uses a 16-unit grid so the framing marks stay legible in the Dock.
let directory = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1,2] {
        let side = base * scale
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        let context = NSGraphicsContext(bitmapImageRep: image)!
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: CGFloat(side) / 16, y: CGFloat(side) / 16)
        let shell = NSBezierPath(roundedRect: NSRect(x: 1, y: 1, width: 14, height: 14), xRadius: 3, yRadius: 3)
        NSColor(srgbRed: 0.06, green: 0.12, blue: 0.18, alpha: 1).setFill()
        shell.fill()
        let mount = NSBezierPath()
        mount.move(to: NSPoint(x: 3, y: 9))
        mount.line(to: NSPoint(x: 3, y: 8))
        mount.appendArc(withCenter: NSPoint(x: 8, y: 8), radius: 5, startAngle: 180, endAngle: 360)
        mount.line(to: NSPoint(x: 13, y: 9))
        mount.lineWidth = 1.25; mount.lineCapStyle = .round
        NSColor.white.setStroke(); mount.stroke()
        NSColor(srgbRed: 0.22, green: 0.86, blue: 0.77, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: 4.5, y: 5.5, width: 7, height: 7)).fill()
        NSColor(srgbRed: 0.06, green: 0.12, blue: 0.18, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: 6, y: 7, width: 4, height: 4)).fill()
        NSColor.white.setFill()
        NSBezierPath(ovalIn: NSRect(x: 8, y: 9, width: 1.25, height: 1.25)).fill()
        NSGraphicsContext.restoreGraphicsState()
        let file = "icon_\(base)x\(base)" + (scale == 2 ? "@2x" : "") + ".png"
        try image.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(file))
    }
}
