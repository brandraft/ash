import Foundation

/// Length-prefixed UTF-8 and little-endian integers. Reject a partial or foreign snapshot.
public struct CatalogCache: Sendable {
    public let url: URL
    private let build: String
    private let language: String
    public init(url: URL = URL.cachesDirectory.appending(path: "Ash/catalog.bin"),
                build: String = ProcessInfo.processInfo.operatingSystemVersionString,
                language: String = Locale.preferredLanguages.first ?? "en") {
        self.url = url
        self.build = build
        self.language = language
    }

    public func save(_ items: [Launchable]) throws {
        var data = Data("ASHC\u{2}".utf8)
        func integer<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        func string(_ value: String) throws {
            guard let size = UInt32(exactly: value.utf8.count) else { throw CocoaError(.fileWriteUnknown) }
            integer(size)
            data.append(contentsOf: value.utf8)
        }
        func strings(_ values: [String]) throws {
            guard let count = UInt16(exactly: values.count) else { throw CocoaError(.fileWriteUnknown) }
            integer(count)
            for value in values { try string(value) }
        }
        try string(build)
        try string(language)
        // Folders and commands are cheap to list and are never scanned, so only
        // apps and panes are kept.
        let items = items.filter { $0.kind == .app || $0.kind == .settingsPane }
        guard let count = UInt32(exactly: items.count) else { throw CocoaError(.fileWriteUnknown) }
        integer(count)
        for item in items {
            integer(UInt8(item.kind == .app ? 0 : 1))
            try string(item.id)
            try string(item.name)
            try strings(item.aliases)
            try strings(item.searchTerms)
            try string(item.url.absoluteString)
            try string(item.bundleID ?? "")
            integer(item.modified.timeIntervalSinceReferenceDate.bitPattern)
            if let info = item.infoModified {
                integer(UInt8(1))
                integer(info.timeIntervalSinceReferenceDate.bitPattern)
            } else {
                integer(UInt8(0))
            }
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    public func load() -> [Launchable]? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.starts(with: "ASHC\u{2}".utf8) else { return nil }
        return try? data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) throws -> [Launchable] in
            var at = 5
            let invalid = CocoaError(.fileReadCorruptFile)
            func integer<T: FixedWidthInteger>(_ type: T.Type) throws -> T {
                guard bytes.count - at >= MemoryLayout<T>.size else { throw invalid }
                defer { at += MemoryLayout<T>.size }
                return T(littleEndian: bytes.loadUnaligned(fromByteOffset: at, as: T.self))
            }
            func string() throws -> String {
                let size = try Int(integer(UInt32.self))
                guard size <= bytes.count - at else { throw invalid }
                defer { at += size }
                return String(decoding: bytes[at..<at + size], as: UTF8.self)
            }
            func strings() throws -> [String] {
                let count = try Int(integer(UInt16.self))
                guard count <= (bytes.count - at) / 4 else { throw invalid }
                return try (0..<count).map { _ in try string() }
            }
            guard try string() == build, try string() == language else { throw invalid }
            let count = try Int(integer(UInt32.self))
            guard count <= (bytes.count - at) / 30 else { throw invalid }
            let items = try (0..<count).map { _ in
                let kind = try integer(UInt8.self)
                let id = try string(), name = try string(), aliases = try strings(), terms = try strings()
                guard kind <= 1, let url = try URL(string: string()) else { throw invalid }
                let bundle = try string()
                let modified = try Double(bitPattern: integer(UInt64.self))
                let hasInfo = try integer(UInt8.self)
                guard modified.isFinite, hasInfo <= 1 else { throw invalid }
                var info: Date?
                if hasInfo == 1 {
                    let timestamp = try Double(bitPattern: integer(UInt64.self))
                    guard timestamp.isFinite else { throw invalid }
                    info = Date(timeIntervalSinceReferenceDate: timestamp)
                }
                return Launchable(id: id, name: name, aliases: aliases, searchTerms: terms, kind: kind == 0 ? .app : .settingsPane,
                                  url: url, modified: Date(timeIntervalSinceReferenceDate: modified),
                                  bundleID: bundle.isEmpty ? nil : bundle, infoModified: info)
            }
            guard at == bytes.count else { throw invalid }
            return items
        }
    }
}
