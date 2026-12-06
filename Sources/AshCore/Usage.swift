import Foundation

/// What the user opens, and what they typed to open it. Every count decays
/// with a two-week half-life and every table has a hard cap, so the file stays
/// a few kilobytes no matter how long Ash runs.
public struct Usage: Codable, Sendable, Equatable {
    struct Score: Codable, Sendable, Equatable {
        var value: Double
        var at: Date

        func decayed(to now: Date) -> Double {
            value * pow(0.5, now.timeIntervalSince(at) / Usage.halfLife)
        }
    }

    static let halfLife: TimeInterval = 14 * 24 * 3600
    static let maxItems = 1000
    static let maxQueries = 1000
    static let maxPicksPerQuery = 4
    static let maxQueryLength = 32

    /// Launches per item id.
    var launches: [String: Score] = [:]
    /// Typed query → item id → how often that query ended in that item.
    var picks: [String: [String: Score]] = [:]

    public init() {}

    public mutating func record(_ id: String, query: String, now: Date = .now) {
        launches[id] = Score(value: (launches[id]?.decayed(to: now) ?? 0) + 1, at: now)
        let key = Usage.key(query)
        if !key.isEmpty, key.count <= Usage.maxQueryLength {
            var forQuery = picks[key] ?? [:]
            forQuery[id] = Score(value: (forQuery[id]?.decayed(to: now) ?? 0) + 1, at: now)
            picks[key] = Usage.keepTop(forQuery, Usage.maxPicksPerQuery, now)
        }
        if launches.count > Usage.maxItems { launches = Usage.keepTop(launches, Usage.maxItems * 9 / 10, now) }
        if picks.count > Usage.maxQueries {
            let keep = Set(picks.mapValues { $0.values.map { $0.decayed(to: now) }.max() ?? 0 }
                .sorted { $0.value > $1.value }
                .prefix(Usage.maxQueries * 9 / 10)
                .map(\.key))
            picks = picks.filter { keep.contains($0.key) }
        }
    }

    /// Decayed launch count for an item.
    public func frecency(_ id: String, now: Date = .now) -> Double {
        launches[id]?.decayed(to: now) ?? 0
    }

    /// Decayed count of times this exact query ended in this item.
    public func picked(_ id: String, for query: String, now: Date = .now) -> Double {
        picks[Usage.key(query)]?[id]?.decayed(to: now) ?? 0
    }

    static func key(_ query: String) -> String {
        String(decoding: Query(query).compact, as: UTF8.self)
    }

    static func keepTop(_ scores: [String: Score], _ n: Int, _ now: Date) -> [String: Score] {
        guard scores.count > n else { return scores }
        return Dictionary(uniqueKeysWithValues: scores.sorted { $0.value.decayed(to: now) > $1.value.decayed(to: now) }.prefix(n).map { ($0.key, $0.value) })
    }
}

/// Persists `Usage` off the main thread, at most once every two seconds,
/// with an atomic write.
public final class UsageFile: @unchecked Sendable {
    let url: URL
    let queue = DispatchQueue(label: "ash.usage", qos: .utility)
    var pending: Usage?

    public init(url: URL) { self.url = url }

    public func load() -> Usage {
        guard let data = try? Data(contentsOf: url), let usage = try? JSONDecoder().decode(Usage.self, from: data) else {
            return Usage()
        }
        return usage
    }

    public func save(_ usage: Usage) {
        queue.async {
            let scheduled = self.pending != nil
            self.pending = usage
            guard !scheduled else { return }
            self.queue.asyncAfter(deadline: .now() + 2) { self.flush() }
        }
    }

    public func flushNow() { queue.sync { flush() } }

    private func flush() {
        guard let usage = pending else { return }
        pending = nil
        guard let data = try? JSONEncoder().encode(usage) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}
