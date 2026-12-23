// Draws the app icon. Run: swift scripts/make-icon.swift <.iconset folder>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
// The same colours as the three agents in the widget.
let orange = NSColor(srgbRed: 0.96, green: 0.62, blue: 0.47, alpha: 1)
let mint = NSColor(srgbRed: 0.40, green: 0.85, blue: 0.70, alpha: 1)
let blue = NSColor(srgbRed: 0.52, green: 0.68, blue: 1, alpha: 1)

/// Arcs run clockwise from the top, measured in fractions of a turn.
func arc(_ radius: CGFloat, _ width: CGFloat, from: CGFloat, to: CGFloat, _ color: NSColor) {
    let path = NSBezierPath()
    path.appendArc(withCenter: NSPoint(x: 512, y: 512), radius: radius, startAngle: 90 - from * 360, endAngle: 90 - to * 360, clockwise: true)
    path.lineWidth = width
    path.lineCapStyle = .round
    color.setStroke()
    path.stroke()
}

func percent(_ size: CGFloat) {
    let base = NSFont.systemFont(ofSize: size, weight: .bold)
    let font = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: "%", attributes: [.font: font, .foregroundColor: NSColor.white]))
    // Centre on the actual glyphs, not the line box.
    let box = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    let context = NSGraphicsContext.current!.cgContext
    context.textPosition = CGPoint(x: 512 - box.midX, y: 512 - box.midY)
    CTLineDraw(line, context)
}

func draw(pixels: Int) {
    let small = pixels <= 32
    // An 824 square on a 1024 grid is the standard macOS icon size.
    let plate = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(starting: NSColor(srgbRed: 0.24, green: 0.25, blue: 0.30, alpha: 1), ending: NSColor(srgbRed: 0.08, green: 0.08, blue: 0.11, alpha: 1))!.draw(in: plate, angle: -90)
    NSGraphicsContext.saveGraphicsState()
    plate.addClip()
    NSColor.white.withAlphaComponent(0.22).setStroke()
    plate.lineWidth = 10
    plate.stroke()
    NSGraphicsContext.restoreGraphicsState()

    // One ring in three parts for three agents. Small sizes are bolder and drop the % sign, which would be unreadable.
    let width: CGFloat = small ? 120 : 88
    let gap: CGFloat = small ? 0.06 : 0.04
    for (i, color) in [mint, blue, orange].enumerated() {
        arc(262, width, from: CGFloat(i) / 3 + gap, to: CGFloat(i + 1) / 3 - gap, color)
    }
    if !small { percent(290) }
}

try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.cgContext.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
        draw(pixels: pixels)
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name))
    }
}
