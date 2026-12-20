import AppKit

// An open book forming the walls of a house.
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSGraphicsContext.current!.cgContext.scaleBy(x: CGFloat(pixels)/1024, y: CGFloat(pixels)/1024)
        let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824),
                                xRadius: 184, yRadius: 184)
        NSGradient(starting: NSColor(srgbRed: 0.08, green: 0.23, blue: 0.28, alpha: 1),
                   ending: NSColor(srgbRed: 0.13, green: 0.61, blue: 0.57, alpha: 1))!.draw(in: tile, angle: 90)
        let roof = NSBezierPath()
        roof.move(to: NSPoint(x: 222, y: 503))
        roof.line(to: NSPoint(x: 512, y: 754))
        roof.line(to: NSPoint(x: 802, y: 503))
        roof.lineWidth = 60
        roof.lineJoinStyle = .round
        roof.lineCapStyle = .round
        NSColor.white.set()
        roof.stroke()
        for sign: CGFloat in [-1, 1] {
            let page = NSBezierPath()
            page.move(to: NSPoint(x: 512 + sign*22, y: 266))
            page.line(to: NSPoint(x: 512 + sign*22, y: 480))
            page.curve(to: NSPoint(x: 512 + sign*213, y: 522),
                       controlPoint1: NSPoint(x: 512 + sign*83, y: 513),
                       controlPoint2: NSPoint(x: 512 + sign*151, y: 522))
            page.line(to: NSPoint(x: 512 + sign*213, y: 308))
            page.curve(to: NSPoint(x: 512 + sign*22, y: 266),
                       controlPoint1: NSPoint(x: 512 + sign*151, y: 308),
                       controlPoint2: NSPoint(x: 512 + sign*83, y: 299))
            NSColor.white.withAlphaComponent(sign < 0 ? 1 : 0.78).setFill()
            page.fill()
        }
        NSGraphicsContext.current = nil
        let suffix = scale == 2 ? "@2x" : ""
        let path = ".build/House.iconset/icon_\(points)x\(points)\(suffix).png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    }
}
