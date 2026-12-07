import AppKit
import AshCore
import Darwin
import CryptoKit

/// The index is a binary property list of keys in slot order. The first tile
/// starts on a 16 KB boundary so its pixels occupy separate file-backed pages.
private enum Tile {
    static let side = 64
    static let stride = side * side * 4
    static let magic = Data([0x41, 0x53, 0x48, 0x49, 1, 0, 0, 0])
    static let colorSpace = CGColorSpaceCreateDeviceRGB()
    static let bitmap = CGBitmapInfo.byteOrder32Little.union(.init(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue))
    static func aligned(_ size: Int) -> Int { (size + stride - 1) / stride * stride }

    static func render(path: String, appearance: NSAppearance) -> CGContext? {
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: side * 4, space: colorSpace, bitmapInfo: bitmap.rawValue) else { return nil }
        let frame = CGRect(x: 0, y: 0, width: side, height: side)
        context.clear(frame)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        context.interpolationQuality = .high
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        appearance.performAsCurrentDrawingAppearance {
            NSWorkspace.shared.icon(forFile: path).draw(in: frame)
        }
        return context
    }
}

/// Immutable after construction. Each image provider retains the mapping,
/// including when a new atlas has already replaced the underlying file.
private final class MappedAtlas: @unchecked Sendable {
    private let address: UnsafeMutableRawPointer
    private let size: Int
    private let tileOffset: Int
    let slots: [String: Int]

    init?(url: URL) {
        let fd = open(url.path, O_RDONLY | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_size >= 12,
              let base = mmap(nil, Int(info.st_size), PROT_READ, MAP_PRIVATE, fd, 0), base != MAP_FAILED else { return nil }
        let size = Int(info.st_size)
        var valid = false
        defer { if !valid { munmap(base, size) } }
        guard UnsafeRawBufferPointer(start: base, count: Tile.magic.count).elementsEqual(Tile.magic) else { return nil }
        let length = Int(UInt32(littleEndian: base.loadUnaligned(fromByteOffset: 8, as: UInt32.self)))
        let offset = Tile.aligned(12 + length)
        guard offset <= size, length > 0, (size - offset).isMultiple(of: Tile.stride) else { return nil }
        let index = Data(bytesNoCopy: base.advanced(by: 12), count: length, deallocator: .none)
        guard let keys = try? PropertyListDecoder().decode([String].self, from: index),
              keys.count == (size - offset) / Tile.stride, Set(keys).count == keys.count else { return nil }
        slots = Dictionary(uniqueKeysWithValues: keys.enumerated().map { ($1, $0) })
        address = base
        self.size = size
        tileOffset = offset
        valid = true
    }

    deinit { munmap(address, size) }

    func pixels(for key: String) -> UnsafeMutableRawPointer? {
        slots[key].map { address.advanced(by: tileOffset + $0 * Tile.stride) }
    }

    func image(for key: String) -> CGImage? {
        guard let pixels = pixels(for: key) else { return nil }
        let owner = Unmanaged.passRetained(self)
        guard let provider = CGDataProvider(dataInfo: owner.toOpaque(), data: pixels, size: Tile.stride, releaseData: { info, _, _ in
            if let info { Unmanaged<MappedAtlas>.fromOpaque(info).release() }
        }) else { owner.release(); return nil }
        return CGImage(width: Tile.side, height: Tile.side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: Tile.side * 4,
                       space: Tile.colorSpace, bitmapInfo: Tile.bitmap, provider: provider, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent)
    }
}

@MainActor
final class IconAtlas {
    private nonisolated static let settingsPath = "/System/Applications/System Settings.app"
    private let directory: URL
    private let queue = DispatchQueue(label: "ash.icons", qos: .utility)
    private var generation = 0
    private var keyForID: [String: String] = [:]
    private var mapped: MappedAtlas?
    private var images: [String: CGImage] = [:]

    init(directory: URL = URL.cachesDirectory.appending(path: "Ash")) {
        self.directory = directory
    }

    func icon(for item: Launchable) -> CGImage? {
        guard let key = keyForID[item.id] else { return nil }
        if let hit = images[key] { return hit }
        let image = mapped?.image(for: key)
        images[key] = image
        return image
    }

    static func styleKey(build: String = ProcessInfo.processInfo.operatingSystemVersionString,
                         defaults: [String: Any] = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain) ?? [:]) -> String {
        let iconSettings = defaults.filter { $0.key.hasPrefix("AppleIconAppearance") }
        // XML property lists serialize dictionary keys in sorted order.
        let data = (try? PropertyListSerialization.data(fromPropertyList: [build, iconSettings], format: .xml, options: 0)) ?? Data(build.utf8)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    func warm(_ items: [Launchable], appearance: NSAppearance, styleKey: String = IconAtlas.styleKey(),
              done: @escaping @MainActor @Sendable () -> Void) {
        generation += 1
        let requested = generation
        guard !items.isEmpty else {
            keyForID.removeAll()
            images.removeAll()
            mapped = nil
            done()
            return
        }
        let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        queue.async { [directory] in
            guard let appearance = NSAppearance(named: dark ? .darkAqua : .aqua) else { return }
            let url = directory.appending(path: "icons-\(dark ? "darkAqua" : "aqua")-\(styleKey).atlas")
            var paths: [String: String] = [:]
            var keys: [String: String] = [:]
            let settings = items.first { $0.id == Self.settingsPath }
            // Commands draw a symbol instead of an icon.
            for item in items where !item.isCommand {
                let source = item.kind == .settingsPane ? settings : item
                let path = source?.id ?? Self.settingsPath
                let key = "\(path)|\(source?.modified.timeIntervalSinceReferenceDate.bitPattern ?? 0)|\(source?.infoModified?.timeIntervalSinceReferenceDate.bitPattern ?? 0)"
                keys[item.id] = key
                paths[key] = path
            }
            let existing = MappedAtlas(url: url)
            var atlas = existing
            var fallback: [String: CGImage] = [:]
            // Rewrite only for a missing tile. Spare tiles are harmless, and the
            // launch index (no folders yet) must not drop what the scan adds back.
            if !paths.keys.allSatisfy({ existing?.slots[$0] != nil }) {
                do {
                    try Self.write(paths: paths, reusing: existing, appearance: appearance, to: url)
                    guard let updated = MappedAtlas(url: url) else { throw CocoaError(.fileReadCorruptFile) }
                    atlas = updated
                } catch {
                    for (key, path) in paths where existing?.slots[key] == nil {
                        fallback[key] = autoreleasepool { Tile.render(path: path, appearance: appearance)?.makeImage() }
                    }
                }
            }
            if atlas != nil, let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
                for file in files where file.lastPathComponent.hasPrefix("icons-") && file.pathExtension == "atlas"
                    && !file.lastPathComponent.hasSuffix("-\(styleKey).atlas") {
                    try? FileManager.default.removeItem(at: file)
                }
            }
            DispatchQueue.main.async { [keys, atlas, fallback] in
                guard self.generation == requested else { return }
                self.keyForID = keys
                self.mapped = atlas
                self.images = fallback
                done()
            }
        }
    }

    private nonisolated static func write(paths: [String: String], reusing existing: MappedAtlas?,
                                           appearance: NSAppearance, to url: URL) throws {
        defer { withExtendedLifetime(existing) {} }
        let keys = paths.keys.sorted()
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let index = try encoder.encode(keys)
        guard var length = UInt32(exactly: index.count)?.littleEndian else { throw CocoaError(.fileWriteUnknown) }
        var header = Tile.magic
        withUnsafeBytes(of: &length) { header.append(contentsOf: $0) }
        header.append(index)
        header.count = Tile.aligned(header.count)
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let temporary = directory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temporary) }
        try header.write(to: temporary)
        let file = try FileHandle(forWritingTo: temporary)
        try file.seekToEnd()
        for key in keys {
            try autoreleasepool {
                if let pixels = existing?.pixels(for: key) {
                    try file.write(contentsOf: Data(bytesNoCopy: pixels, count: Tile.stride, deallocator: .none))
                } else if let path = paths[key], let context = Tile.render(path: path, appearance: appearance), let pixels = context.data {
                    try withExtendedLifetime(context) {
                        try file.write(contentsOf: Data(bytesNoCopy: pixels, count: Tile.stride, deallocator: .none))
                    }
                } else {
                    throw CocoaError(.fileWriteUnknown)
                }
            }
        }
        try file.close()
        guard rename(temporary.path, url.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }
}
