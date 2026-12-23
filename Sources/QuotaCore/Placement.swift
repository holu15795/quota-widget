import CoreGraphics

/// Where to put the widget (bottom-left corner). `savedTopLeft` is the saved top-left corner,
/// so a taller widget grows downwards. If its screen is gone, it goes to the top right of the main one.
public func placement(savedTopLeft: CGPoint?, size: CGSize, screens: [CGRect], primary: CGRect) -> CGPoint {
    let margin: CGFloat = 16
    let home = CGPoint(x: primary.maxX - size.width - margin, y: primary.maxY - size.height - margin)
    guard let saved = savedTopLeft else { return home }
    let frame = CGRect(x: saved.x, y: saved.y - size.height, width: size.width, height: size.height)

    func visibleArea(_ screen: CGRect) -> CGFloat {
        let overlap = screen.intersection(frame)
        return overlap.isNull ? 0 : overlap.width * overlap.height
    }
    guard let screen = screens.max(by: { visibleArea($0) < visibleArea($1) }), visibleArea(screen) > 0 else { return home }
    return CGPoint(
        x: max(screen.minX, min(frame.minX, screen.maxX - size.width)),
        y: max(screen.minY, min(frame.minY, screen.maxY - size.height)))
}
