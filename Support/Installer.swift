import AppKit

// A Retina and standard-resolution Finder background. The actual app and
// Applications icons are laid out by Finder using dmg-settings.py.
let directory = URL(fileURLWithPath: CommandLine.arguments[1])
for scale in [1, 2] {
    let width = 620, height = 360
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width * scale, pixelsHigh: height * scale,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = context
    context.cgContext.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
    func rgb(_ hex: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
    let canvas = NSRect(x: 0, y: 0, width: width, height: height)
    NSGradient(starting: rgb(0xE1F4EC), ending: rgb(0xFAF9F4))!.draw(in: canvas, angle: 82)
    func label(_ string: String, _ y: CGFloat, _ font: NSFont, _ color: Int) {
        let text = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: rgb(color)])
        text.draw(at: NSPoint(x: (620 - text.size().width) / 2, y: y))
    }
    label("Install Tracker", 295, .systemFont(ofSize: 26, weight: .semibold), 0x142E31)
    label("Drag Tracker to Applications.", 269, .systemFont(ofSize: 15), 0x345453)
    let ink = rgb(0x187966)
    ink.setStroke()
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 270, y: 184))
    arrow.line(to: NSPoint(x: 350, y: 184))
    arrow.move(to: NSPoint(x: 334, y: 199))
    arrow.line(to: NSPoint(x: 350, y: 184))
    arrow.line(to: NSPoint(x: 334, y: 169))
    arrow.lineWidth = 4
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    arrow.stroke()
    label("Eject this disk, then open Tracker from Applications.", 35, .systemFont(ofSize: 13), 0x345453)
    NSGraphicsContext.restoreGraphicsState()
    let name = scale == 1 ? "install.png" : "install@2x.png"
    try rep.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(name))
}
