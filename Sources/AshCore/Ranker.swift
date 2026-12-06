import Foundation

/// The catalog with every name pre-folded for matching.
public struct SearchIndex: Sendable {
    public let items: [Launchable]
    let keys: [[SearchKey]]

    public init(_ items: [Launchable]) {
        self.items = items
        keys = items.map { [SearchKey($0.name)] + $0.aliases.map(SearchKey.init) }
    }
}

public enum Ranker {
    /// Ranks items for a query. Match tier decides first, so a prefix match
    /// always beats a scattered one, except that an item this exact query has
    /// opened before is lifted just under exact matches. Inside a tier, match
    /// quality and decayed launch counts decide.
    public static func rank(_ text: String, in index: SearchIndex, usage: Usage, limit: Int = 8, now: Date = .now) -> [Launchable] {
        let query = Query(text)
        guard !query.isEmpty else { return [] }
        struct Scored { let item: Int; let tier: Double; let within: Double }
        var scored: [Scored] = []
        scored.reserveCapacity(64)
        var bestTier = Match.Tier.typo
        for (i, keys) in index.keys.enumerated() {
            var best: (match: Match, alias: Bool)?
            for (k, key) in keys.enumerated() {
                guard let m = Matcher.match(query, key) else { continue }
                let alias = k > 0
                // A former name only wins when it matches strictly better.
                if best == nil || m > best!.match && !(alias && m.tier == best!.match.tier) {
                    best = (m, alias)
                }
            }
            guard let (match, alias) = best else { continue }
            let item = index.items[i]
            bestTier = max(bestTier, match.tier)
            var tier = Double(match.tier.rawValue)
            let picked = usage.picked(item.id, for: text, now: now)
            if picked > 0, match.tier < .exact {
                tier = Double(Match.Tier.prefix.rawValue) + 0.5 + min(picked, 10) / 100
            }
            let f = usage.frecency(item.id, now: now)
            var within = match.quality * 3 + 5 * f / (f + 10)
            if alias { within -= 0.2 }
            if item.kind == .settingsPane { within -= 0.75 }
            // Shorter names first when all else is equal: "Notes" before "Notion".
            within -= Double(item.name.count) * 0.001
            scored.append(Scored(item: i, tier: tier, within: within))
        }
        // Typo matches are a last resort, not filler under good results.
        if bestTier > .subsequence {
            scored.removeAll { $0.tier == Double(Match.Tier.typo.rawValue) }
        }
        scored.sort {
            if $0.tier != $1.tier { return $0.tier > $1.tier }
            if $0.within != $1.within { return $0.within > $1.within }
            return index.items[$0.item].name < index.items[$1.item].name
        }
        return scored.prefix(limit).map { index.items[$0.item] }
    }
}
