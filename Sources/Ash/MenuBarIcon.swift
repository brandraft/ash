import AppKit

/// The menu bar glyph: the app icon's search capsule and magnifier, its right
/// end crumbling into cells. A template image, so macOS tints it.
enum MenuBarIcon {
    static func image() -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 16), flipped: true) { _ in
            guard let cg = NSGraphicsContext.current?.cgContext else { return false }
            NSColor.black.setFill()
            // The capsule: rounded on the left, cut square where it starts to crumble.
            let body = NSBezierPath()
            body.move(to: NSPoint(x: 12, y: 4))
            body.line(to: NSPoint(x: 5, y: 4))
            body.appendArc(withCenter: NSPoint(x: 5, y: 8), radius: 4, startAngle: 270, endAngle: 90, clockwise: true)
            body.line(to: NSPoint(x: 12, y: 12))
            body.close()
            body.fill()
            // The crumbling edge, then cells drifting up and away. Whole
            // points, so 1x displays draw them sharp.
            for (x, y, side) in [(12.0, 4.0, 1.0), (12.0, 6.0, 2.0), (12.0, 9.0, 1.0), (12.0, 11.0, 1.0), (13.0, 10.0, 1.0),
                                  (15.0, 7.0, 2.0), (17.0, 3.0, 2.0), (15.0, 11.0, 1.0), (14.0, 4.0, 1.0)] {
                NSBezierPath(rect: NSRect(x: x, y: y, width: side, height: side)).fill()
            }
            // The magnifier, cut out of the capsule.
            cg.setBlendMode(.clear)
            let lens = NSBezierPath(ovalIn: NSRect(x: 2.5, y: 5.5, width: 5, height: 5))
            lens.lineWidth = 1.2
            lens.stroke()
            let handle = NSBezierPath()
            handle.move(to: NSPoint(x: 7.2, y: 9.7))
            handle.line(to: NSPoint(x: 9.0, y: 11.5))
            handle.lineWidth = 1.5
            handle.lineCapStyle = .round
            handle.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Ash"
        return image
    }
}
