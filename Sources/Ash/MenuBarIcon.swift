import AppKit

/// The menu bar glyph: the app icon without its mat, a square plate with the
/// ash key cut out of it. A template image, so macOS tints it.
enum MenuBarIcon {
    static func image() -> NSImage {
        let image = NSImage(size: NSSize(width: 16, height: 16), flipped: true) { _ in
            let plate = NSBezierPath(rect: NSRect(x: 2, y: 2, width: 12, height: 12))
            plate.append(key(centre: NSPoint(x: 8, y: 8), length: 9.24))
            plate.windingRule = .evenOdd
            NSColor.black.setFill()
            plate.fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Ash"
        return image
    }

    /// The ash key, upright, as in icon/Ash.icon: pointed at the bottom, round
    /// at the top. Its half-width at t along it is t^0.75 (1 - t)^0.3, scaled
    /// so the widest point is 0.19 of its length.
    private static func key(centre: NSPoint, length: CGFloat) -> NSBezierPath {
        let a = 0.75, b = 0.3
        let peak = pow(a / (a + b), a) * pow(b / (a + b), b)
        let bottom = centre.y + length / 2
        let points = (0...48).map { i -> (CGFloat, CGFloat) in
            let t = Double(i) / 48
            return (bottom - length * t, length * 0.095 * pow(t, a) * pow(1 - t, b) / peak)
        }
        let path = NSBezierPath()
        path.move(to: NSPoint(x: centre.x, y: bottom))
        for (y, h) in points { path.line(to: NSPoint(x: centre.x + h, y: y)) }
        for (y, h) in points.reversed() { path.line(to: NSPoint(x: centre.x - h, y: y)) }
        path.close()
        return path
    }
}
