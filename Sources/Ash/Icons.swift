import AppKit
import AshCore

/// App icons, drawn once into small bitmaps. `NSWorkspace` hands back lazy
/// multi-resolution images that cost ~4 ms each the first time they draw,
/// which is a dropped frame when eight new rows appear; a pre-drawn bitmap
/// costs nothing. Thirty-two points at 2x is about 16 KB per app. Icons are
/// drawn in the panel's appearance, so dark and tinted icon styles show.
final class Icons: @unchecked Sendable {
    static let points: CGFloat = 32
    private static let settingsApp = "/System/Applications/System Settings.app"
    private var cache: [String: NSImage] = [:]
    private var items: [Launchable] = []
    private var drawingAppearance = NSAppearance(named: .aqua)!
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "ash.icons", qos: .utility)

    /// Set when the panel opens. A change redraws every icon in the background.
    @MainActor var appearance: NSAppearance {
        get { lock.withLock { drawingAppearance } }
        set {
            let changed = lock.withLock {
                defer { drawingAppearance = newValue }
                return drawingAppearance.name != newValue.name
            }
            if changed { warm(lock.withLock { items }) }
        }
    }

    private func cacheKey(_ item: Launchable, _ appearance: NSAppearance) -> String {
        let path = item.kind == .settingsPane ? Icons.settingsApp : item.id
        return path + "|" + String(item.modified.timeIntervalSince1970) + "|" + appearance.name.rawValue
    }

    func icon(for item: Launchable) -> NSImage {
        let path = item.kind == .settingsPane ? Icons.settingsApp : item.id
        let (key, appearance, hit): (String, NSAppearance, NSImage?) = lock.withLock {
            let key = cacheKey(item, drawingAppearance)
            return (key, drawingAppearance, cache[key])
        }
        if let hit { return hit }
        let image = render(NSWorkspace.shared.icon(forFile: path), in: appearance)
        lock.withLock { cache[key] = image }
        return image
    }

    /// Draws every icon in the background so the first search is as fast as
    /// the hundredth. Keeps only the current appearance and apps still there.
    func warm(_ items: [Launchable], then done: (@MainActor @Sendable () -> Void)? = nil) {
        lock.withLock { self.items = items }
        queue.async {
            self.lock.withLock {
                let keep = Set(items.map { self.cacheKey($0, self.drawingAppearance) })
                self.cache = self.cache.filter { keep.contains($0.key) }
            }
            for item in items { _ = self.icon(for: item) }
            if let done { DispatchQueue.main.async { done() } }
        }
    }

    private func render(_ source: NSImage, in appearance: NSAppearance) -> NSImage {
        let pixels = Int(Icons.points * 2)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep)
        else { return source }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        appearance.performAsCurrentDrawingAppearance {
            source.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        }
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: NSSize(width: Icons.points, height: Icons.points))
        image.addRepresentation(rep)
        return image
    }
}
