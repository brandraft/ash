import AshNumbat
import Foundation

/// A Numbat context. Creating one loads the prelude (about 50 ms), so it is
/// built off the main thread; evaluating takes well under a millisecond and
/// happens on the main thread, one owner at a time.
public final class Calculator: @unchecked Sendable {
    private let handle: OpaquePointer

    /// `ratesXML` is the ECB daily feed; without it currencies are unknown.
    public init?(ratesXML: String?) {
        let made = ratesXML.map { ash_calc_new($0) } ?? ash_calc_new(nil)
        guard let made else { return nil }
        handle = made
    }

    deinit { ash_calc_free(handle) }

    public func evaluate(_ input: String) -> String? {
        guard let out = ash_calc_eval(handle, input) else { return nil }
        defer { ash_string_free(out) }
        return String(cString: out)
    }
}

/// The ECB's daily reference rates, cached on disk so currencies work
/// offline and at launch. Fetched only when the panel opens and the cache is
/// older than twelve hours, so Ash never wakes up on a timer for it.
public struct ExchangeRates: Sendable {
    public static let feed = URL(string: "https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml")!
    static let maxAge: TimeInterval = 12 * 3600

    public let cache: URL

    public init(cache: URL) { self.cache = cache }

    public func cached() -> String? {
        guard let data = try? Data(contentsOf: cache) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func isStale(now: Date = .now) -> Bool {
        let modified = (try? cache.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        return modified.map { now.timeIntervalSince($0) > ExchangeRates.maxAge } ?? true
    }

    /// Downloads and caches the feed. Returns nil if it could not be fetched
    /// or does not look like the feed.
    public func refresh() async -> String? {
        var request = URLRequest(url: ExchangeRates.feed, timeoutInterval: 10)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let xml = String(data: data, encoding: .utf8), xml.contains("<Cube currency")
        else { return nil }
        try? FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: cache, options: .atomic)
        return xml
    }
}
