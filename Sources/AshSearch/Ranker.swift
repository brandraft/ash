import AshCatalog
import AshUsage
import Foundation

public enum Ranker {
    private struct Candidate {
        let item: Int
        let tier: Double
        let quality: Double
        let weakTypo: Bool
    }

    /// Apps win ties: "Music" is the app before the folder, "Displays" the
    /// pane only when no app is called that. The Lock Screen command comes
    /// before the Lock Screen pane.
    static func kindPenalty(_ kind: Launchable.Kind) -> Double {
        switch kind {
        case .app: 0
        case .folder: 0.5
        case .command: 0.7
        case .settingsPane: 0.75
        }
    }

    public static func rank(_ text: String, in index: SearchIndex, usage: Usage, limit: Int = 8,
                            now: Date = .now, frontmostBundleID: String? = nil,
                            keyboardLayout: KeyboardLayout = .qwerty) -> [Launchable] {
        let first = ranked(text, index, usage, limit, now, frontmostBundleID, keyboardLayout)
        if first.isEmpty, let remapped = keyboardLayout.remapToLatin(text) {
            return ranked(remapped, index, usage, limit, now, frontmostBundleID, .qwerty)
        }
        return first
    }

    private static func ranked(_ text: String, _ index: SearchIndex, _ usage: Usage, _ limit: Int,
                               _ now: Date, _ context: String?, _ layout: KeyboardLayout) -> [Launchable] {
        let query = Query(text)
        guard !query.isEmpty, limit > 0 else { return [] }
        let key = Usage.key(text), decay = usage.decay(at: now)
        var top: [Candidate] = [], weak: [Candidate] = []
        var strong = false
        func effectiveTier(_ match: Match, _ weight: Double) -> Double {
            Double(match.tier.rawValue) - (weight >= 1 ? 1.1 : 0)
        }
        func precedes(_ a: Candidate, _ b: Candidate) -> Bool {
            if a.tier != b.tier { return a.tier > b.tier }
            if a.quality != b.quality { return a.quality > b.quality }
            return index.items[a.item].name < index.items[b.item].name
        }
        func insert(_ c: Candidate, into list: inout [Candidate]) {
            if list.count == limit, let last = list.last, !precedes(c, last) { return }
            let pos = list.firstIndex { precedes(c, $0) } ?? list.count
            list.insert(c, at: pos)
            if list.count > limit { list.removeLast() }
        }
        index.bytes.withUnsafeBufferPointer { arena in
            var i = 0
            while i < index.length.count {
                let item = Int(index.itemIndex[i])
                var best: Match?, penalty = 0.0
                repeat {
                    let at = Int(index.offset[i])
                    let bytes = UnsafeBufferPointer(rebasing: arena[at..<at + Int(index.length[i])])
                    let starts = WordStarts(bits: index.wordStartBits[i], overflow: index.overflow[i] ?? [])
                    let weight = Double(index.aliasWeight[i])
                    if let m = Matcher.match(query, bytes, starts, index.charMask[i], layout) {
                        let priority = (effectiveTier(m, weight), m.quality * 3 - weight)
                        if best.map({ priority > (effectiveTier($0, penalty), $0.quality * 3 - penalty) }) ?? true {
                            best = m
                            penalty = weight
                        }
                    }
                    i += 1
                } while i < index.length.count && Int(index.itemIndex[i]) == item
                guard let match = best else { continue }
                let app = index.items[item]
                // A command acts at once, so it needs a deliberate query: at
                // least three letters that start its words, never a loose
                // match. Learned picks cannot lower that: `sl` is never Sleep.
                if app.isCommand && (query.compact.count < 3 || match.tier < .wordChunks) { continue }
                var tier = effectiveTier(match, penalty)
                strong = strong || tier >= Double(Match.Tier.prefix.rawValue)
                let picked = usage.preference(app.id, key: key, decay: decay)
                if picked > 0 && match.tier < .exact { tier = 5.5 + min(picked, 10) / 100 }
                if picked < 0 { tier -= 1.5 }
                let f = usage.frecency(app.id, decay: decay)
                let transition = usage.transitionScore(from: context, to: app.id, decay: decay)
                let quality = match.quality * 3 + 5 * f / (f + 10) + 2 * transition / (transition + 1)
                    - penalty - kindPenalty(app.kind) - Double(index.nameLength[item]) * 0.001
                let c = Candidate(item: item, tier: tier, quality: quality, weakTypo: match.tier == .typo && match.quality < 0.5 && picked <= 0)
                if c.weakTypo { if !strong { insert(c, into: &weak) } }
                else { insert(c, into: &top) }
            }
        }
        if !strong { for c in weak { insert(c, into: &top) } }
        return top.map { index.items[$0.item] }
    }
}
