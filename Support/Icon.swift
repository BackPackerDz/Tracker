import AppKit

// Generate all native icon sizes without external assets.
let directory = URL(fileURLWithPath: CommandLine.arguments[1])
for points in [16,32,128,256,512] {
    for scale in [1,2] {
        let pixels = points * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        let ctx = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.current = ctx
        ctx.cgContext.scaleBy(x: CGFloat(pixels)/1024, y: CGFloat(pixels)/1024)
        let plate = NSBezierPath(roundedRect: CGRect(x: 98, y: 98, width: 828, height: 828), xRadius: 190, yRadius: 190)
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.22)
        shadow.shadowOffset = NSSize(width: 0, height: -12)
        shadow.shadowBlurRadius = CGFloat(pixels) * 0.018
        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        NSColor.black.setFill()
        plate.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(starting: NSColor(srgbRed: 0.10, green: 0.24, blue: 0.26, alpha: 1),
                   ending: NSColor(srgbRed: 0.025, green: 0.07, blue: 0.13, alpha: 1))!.draw(in: plate, angle: -70)
        NSColor.white.withAlphaComponent(0.2).setStroke()
        plate.lineWidth = 5
        plate.stroke()
        for (i,h) in [184, 354, 530, 346, 203].enumerated() {
            let bar = NSBezierPath(roundedRect: CGRect(x: 232 + i * 116, y: 512-h/2, width: 96, height: h),
                                   xRadius: 48, yRadius: 48)
            let color = NSColor(srgbRed: 0.24 + CGFloat(i) * 0.13, green: 0.9, blue: 0.76, alpha: 1)
            NSGradient(starting: color, ending: color.blended(withFraction: 0.25, of: .systemTeal)!)!.draw(in: bar, angle: -90)
        }
        NSGraphicsContext.restoreGraphicsState()
        let filename = "icon_\(points)x\(points)" + (scale == 2 ? "@2x" : "") + ".png"
        try rep.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(filename))
    }
}
