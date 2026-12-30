import AppKit

let canvas = NSSize(width: 620, height: 326)
let frame = NSRect(origin: .zero, size: canvas)
let dest = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)

func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255,
            green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func paint() {
    NSGradient(colors: [color(0xfcffff), color(0xf3fbfa), color(0xdff3f5)])!
        .draw(in: frame, angle: 80)

    func panel(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat,
               _ rotation: CGFloat, _ tint: Int, _ opacity: CGFloat) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        var transform = AffineTransform()
        transform.translate(x: x, y: y)
        transform.rotate(byDegrees: rotation)
        let glass = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: 850, height: 600),
                                 xRadius: radius, yRadius: radius)
        glass.transform(using: transform)
        NSGradient(colors: [color(0xffffff, 0.62), color(tint, opacity)])!
            .draw(in: glass, angle: rotation + 90)
        glass.lineWidth = 1.5
        color(0xffffff, 0.87).setStroke()
        glass.stroke()
    }

    panel(-124, 192, 66, 14, 0x22bbaa, 0.73)
    panel(-92, 402, 68, -17, 0x18abb7, 0.76)

    let face = NSFont.systemFont(ofSize: 23, weight: .semibold)
    let text = NSMutableAttributedString(string: "Drag FloatPeg to Applications",
        attributes: [.font: face, .foregroundColor: color(0x16333a), .kern: -0.35])
    let name = (text.string as NSString).range(of: "FloatPeg")
    text.addAttribute(.foregroundColor, value: color(0x007675), range: name)
    text.draw(at: NSPoint(x: ((canvas.width - text.size().width) / 2).rounded(),
                          y: (57 - text.size().height / 2).rounded()))

    let line = NSBezierPath(roundedRect: NSRect(x: 227, y: 170.5, width: 163, height: 3),
                            xRadius: 1.5, yRadius: 1.5)
    NSGradient(colors: [color(0x99dbd8, 0.7), color(0x20acaa), color(0x008785)])!
        .draw(in: line, angle: 0)
    let tip = NSBezierPath()
    tip.move(to: NSPoint(x: 378, y: 159))
    tip.line(to: NSPoint(x: 392, y: 172))
    tip.line(to: NSPoint(x: 378, y: 185))
    tip.lineCapStyle = .round
    tip.lineJoinStyle = .round
    tip.lineWidth = 3
    color(0x008785).setStroke()
    tip.stroke()
}

for scale in [1, 2] {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(canvas.width) * scale,
        pixelsHigh: Int(canvas.height) * scale, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let graphics = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: graphics.cgContext, flipped: true)
    graphics.cgContext.translateBy(x: 0, y: canvas.height * CGFloat(scale))
    graphics.cgContext.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
    paint()
    NSGraphicsContext.restoreGraphicsState()
    rep.size = canvas
    let path = dest.appendingPathComponent(scale == 1 ? "background.png" : "background@2x.png")
    try rep.representation(using: .png, properties: [:])!.write(to: path)
}
