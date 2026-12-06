import Foundation

/// Counts are stored in units of a two-week half-life relative to a common epoch.
public struct Usage: Codable, Sendable, Equatable {
    static let halfLife: TimeInterval = 14 * 86400
    static let maxItems = 1000
    static let maxQueries = 1000
    private var epoch = Date.now
    var launches: [String: Double] = [:]
    var picks: [String: [String: Double]] = [:]
    private var penalties: [String: [String: Double]] = [:]
    private var transitions: [String: [String: Double]] = [:]

    public init() {}

    private enum CodingKeys: String, CodingKey { case epoch, launches, picks, penalties, transitions }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if let epoch = try values.decodeIfPresent(Date.self, forKey: .epoch) {
            self.epoch = epoch
            launches = try values.decode([String: Double].self, forKey: .launches)
            picks = try values.decode([String: [String: Double]].self, forKey: .picks)
            penalties = try values.decode([String: [String: Double]].self, forKey: .penalties)
            transitions = try values.decode([String: [String: Double]].self, forKey: .transitions)
        } else {
            struct LegacyScore: Decodable { let value: Double; let at: Date }
            let counts = try values.decode([String: LegacyScore].self, forKey: .launches)
            let queries = try values.decode([String: [String: LegacyScore]].self, forKey: .picks)
            epoch = counts.values.map(\.at).max() ?? .now
            let origin = epoch
            func scale(_ score: LegacyScore) -> Double {
                score.value * exp2(score.at.timeIntervalSince(origin) / Self.halfLife)
            }
            launches = counts.mapValues(scale)
            picks = queries.mapValues { $0.mapValues(scale) }
        }
    }

    public static func key(_ query: String) -> String {
        let folded = query.utf8.allSatisfy { $0 < 128 } ? query.lowercased()
            : query.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).lowercased()
        return folded.filter { $0.isLetter || $0.isNumber }
    }

    public func decay(at now: Date) -> Double {
        exp2(max(-900, min(900, epoch.timeIntervalSince(now) / Self.halfLife)))
    }

    public mutating func record(_ id: String, query: String, skippedTopID: String? = nil,
                                frontmostBundleID: String? = nil, now: Date = .now) {
        if launches.isEmpty { epoch = now }
        let scale = 1 / decay(at: now)
        launches[id, default: 0] += scale
        if launches.count > Self.maxItems { Self.trim(&launches, to: 900) }
        let key = Self.key(query)
        if !key.isEmpty, key.count <= 32 {
            var prefix = key, dropped = 0
            while !prefix.isEmpty {
                let weight = [1.0, 0.6, 0.35, 0.2][min(dropped, 3)]
                Self.add(scale * weight, to: &picks, source: prefix, id: id, limit: 4)
                prefix.removeLast()
                dropped += 1
            }
            if let skippedTopID, skippedTopID != id {
                // Cancel past positive credit, so one correction can change the next result.
                penalties[key, default: [:]][skippedTopID] = (picks[key]?[skippedTopID] ?? 0) + scale
                Self.trim(&penalties[key, default: [:]], to: 4)
            }
            penalties[key]?[id] = nil
            Self.trimSources(&picks, max: Self.maxQueries)
            Self.trimSources(&penalties, max: Self.maxQueries)
        }
        if let source = frontmostBundleID {
            Self.add(scale, to: &transitions, source: source, id: id, limit: 8)
            Self.trimSources(&transitions, max: 200)
        }
    }

    private static func add(_ weight: Double, to table: inout [String: [String: Double]],
                            source: String, id: String, limit: Int) {
        table[source, default: [:]][id, default: 0] += weight
        trim(&table[source, default: [:]], to: limit)
    }

    private static func trim(_ row: inout [String: Double], to limit: Int) {
        guard row.count > limit else { return }
        row = Dictionary(uniqueKeysWithValues: row.sorted { $0.value > $1.value }.prefix(limit).map { ($0.key, $0.value) })
    }

    private static func trimSources(_ table: inout [String: [String: Double]], max limit: Int) {
        guard table.count > limit else { return }
        var weights = table.mapValues { $0.values.max() ?? 0 }
        trim(&weights, to: limit * 9 / 10)
        table = table.filter { weights[$0.key] != nil }
    }

    public func frecency(_ id: String, now: Date = .now) -> Double { frecency(id, decay: decay(at: now)) }
    public func frecency(_ id: String, decay: Double) -> Double { (launches[id] ?? 0) * decay }
    public func picked(_ id: String, for query: String, now: Date = .now) -> Double {
        (picks[Self.key(query)]?[id] ?? 0) * decay(at: now)
    }
    public func preference(_ id: String, key: String, decay: Double) -> Double {
        ((picks[key]?[id] ?? 0) - (penalties[key]?[id] ?? 0)) * decay
    }
    public func transitionScore(from source: String?, to id: String, now: Date = .now) -> Double {
        transitionScore(from: source, to: id, decay: decay(at: now))
    }
    public func transitionScore(from source: String?, to id: String, decay: Double) -> Double {
        guard let source else { return 0 }
        return (transitions[source]?[id] ?? 0) * decay
    }
}

/// Reads and writes run on the same queue. A damaged primary never replaces a good backup.
public final class UsageFile: Sendable {
    private let url: URL
    private let queue = DispatchQueue(label: "ash.usage", qos: .utility)
    public init(url: URL) { self.url = url }
    private var backup: URL { url.appendingPathExtension("bak") }

    public func load() -> Usage {
        queue.sync {
            for file in [url, backup] {
                if let data = try? Data(contentsOf: file), let usage = try? JSONDecoder().decode(Usage.self, from: data) {
                    return usage
                }
            }
            return Usage()
        }
    }

    public func save(_ usage: Usage) {
        queue.async { [self] in
            do {
                let data = try JSONEncoder().encode(usage)
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                if let old = try? Data(contentsOf: url), (try? JSONDecoder().decode(Usage.self, from: old)) != nil {
                    try old.write(to: backup, options: .atomic)
                } else if !FileManager.default.fileExists(atPath: backup.path) {
                    try data.write(to: backup, options: .atomic)
                }
                try data.write(to: url, options: .atomic)
            } catch { return }
        }
    }

    public func flushNow() { queue.sync {} }
}
