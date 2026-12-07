import Foundation

/// How a query matched a name. Higher tiers always rank above lower ones;
/// `quality` (0...1) orders matches inside a tier.
public struct Match: Sendable, Comparable {
    public enum Tier: Int, Sendable, Comparable {
        case typo = 1, subsequence, substring, wordChunks, prefix, exact
        public static func < (a: Tier, b: Tier) -> Bool { a.rawValue < b.rawValue }
    }

    public let tier: Tier
    public let quality: Double

    public static func < (a: Match, b: Match) -> Bool {
        (a.tier, a.quality) < (b.tier, b.quality)
    }
}

public enum Matcher {
    public static func match(_ query: Query, _ key: SearchKey) -> Match? {
        key.compact.withUnsafeBufferPointer { match(query, $0, key.starts, key.mask, .qwerty) }
    }

    static func match(_ query: Query, _ s: UnsafeBufferPointer<UInt8>, _ starts: WordStarts,
                      _ mask: UInt64, _ layout: KeyboardLayout) -> Match? {
        let q = query.compact
        guard let first = q.first, !s.isEmpty else { return nil }
        let hasNonASCII = (query.mask | mask) >> 63 != 0
        let missing = query.mask & ~mask
        if (hasNonASCII || missing == 0) && q.count <= s.count {
            if query.breaks.allSatisfy(starts.has), s.starts(with: q) {
                return Match(tier: q.count == s.count ? .exact : .prefix, quality: Double(q.count) / Double(s.count))
            }
            if let chunks = wordChunks(query, s, starts) { return Match(tier: .wordChunks, quality: chunks) }
            if q.count >= 2 {
                for i in 0...(s.count - q.count) where s[i] == first && s[i..<i + q.count].elementsEqual(q) {
                    return Match(tier: .substring, quality: 1 - Double(i) / Double(s.count))
                }
            }
            var best: Double?
            if hasNonASCII {
                best = scalarSubsequence(q, s, starts)
            } else {
                for start in starts where s[start] == first {
                    var i = start, adjacent = 0, last = -2, matched = 0
                    for b in q {
                        while i < s.count && s[i] != b { i += 1 }
                        guard i < s.count else { break }
                        if last + 1 == i { adjacent += 1 }
                        last = i
                        i += 1
                        matched += 1
                    }
                    if matched == q.count { best = max(best ?? 0, Double(adjacent) / Double(max(1, q.count - 1))) }
                }
            }
            if let best { return Match(tier: .subsequence, quality: best) }
        }
        guard q.count >= 3, q.count <= 128, q.count <= s.count + 1, !hasNonASCII,
              missing.nonzeroBitCount <= (q.count >= 4 ? 2 : 1) else { return nil }
        var best: Double?
        for start in starts {
            if let cost = editCost(q, s[start...], layout) { best = min(best ?? cost, cost) }
        }
        guard let best else { return nil }
        return Match(tier: .typo, quality: (1.1 - best) * 0.7 + 0.3 * min(1, Double(q.count) / Double(s.count)))
    }

    /// The subsequence match for names and queries outside ASCII. It matches
    /// whole characters, so 设 cannot match 访达 by sharing UTF-8 bytes.
    private static func scalarSubsequence(_ q: [UInt8], _ s: UnsafeBufferPointer<UInt8>, _ starts: WordStarts) -> Double? {
        func width(_ lead: UInt8) -> Int { lead < 0xC0 ? 1 : lead < 0xE0 ? 2 : lead < 0xF0 ? 3 : 4 }
        let characters = q.reduce(0) { $1 & 0xC0 == 0x80 ? $0 : $0 + 1 }
        var best: Double?
        for start in starts where s[start] == q[0] {
            var i = start, j = 0, adjacent = 0, end = -1
            while j < q.count {
                let n = width(q[j])
                guard j + n <= q.count else { return best }
                // A lead byte never appears inside another character, so a
                // match that starts on one is a whole character.
                while i + n <= s.count && !s[i..<i + n].elementsEqual(q[j..<j + n]) { i += 1 }
                guard i + n <= s.count, !(j == 0 && i != start) else { break }
                if end == i { adjacent += 1 }
                i += n
                end = i
                j += n
            }
            if j == q.count { best = max(best ?? 0, Double(adjacent) / Double(max(1, characters - 1))) }
        }
        return best
    }

    /// Bounded prefix splits. The iterator is copied on the stack. Each recursive
    /// call consumes part of the query, and the visit budget caps ambiguous names.
    private static func wordChunks(_ query: Query, _ s: UnsafeBufferPointer<UInt8>, _ starts: WordStarts) -> Double? {
        let q = query.compact
        var best: Double?, budget = 256
        func search(_ pos: Int, _ words: WordStarts.Iterator, _ pieces: Int, _ skipped: Int) {
            guard pieces < 32 else { return }
            var words = words, skipped = skipped
            while let start = words.next(), budget > 0 {
                budget -= 1
                let score = 1 / Double(pieces + 1) - 0.05 * Double(skipped)
                if let best, score <= best { return }
                if s[start] == q[pos] {
                    let limit = query.breaks.first { $0 > pos } ?? q.count
                    var next = words
                    let end = next.next() ?? s.count
                    var n = 0
                    while pos + n < limit && start + n < end && s[start + n] == q[pos + n] { n += 1 }
                    if pos + n == q.count { best = max(0, score); return }
                    while n > 0 && budget > 0 {
                        search(pos + n, words, pieces + 1, skipped)
                        n -= 1
                    }
                }
                skipped += 1
            }
        }
        search(0, starts.makeIterator(), 0, 0)
        return best
    }

    /// Weighted Damerau-Levenshtein distance to a word prefix. Insertions and
    /// deletions cost one, so only the three cells around the diagonal can win.
    /// The row two steps back accounts for transposed neighboring letters.
    private static func editCost(_ q: [UInt8], _ slice: Slice<UnsafeBufferPointer<UInt8>>, _ layout: KeyboardLayout) -> Double? {
        let n = q.count, base = slice.startIndex
        guard slice.count >= n - 1 else { return nil }
        let limit = n == 3 ? 0.6 : 1.05
        let unreachable = 3.0
        var older = SIMD3<Double>(repeating: unreachable)
        var previous = SIMD3<Double>(unreachable, 0, 1)
        for i in 1...n {
            var row = SIMD3<Double>(repeating: unreachable)
            for cell in 0..<3 {
                let j = i + cell - 1
                if j == 0 { row[cell] = Double(i); continue }
                if j > slice.count { break }
                var cost = previous[cell] + layout.keyDistance(q[i - 1], slice[base + j - 1])
                if cell < 2 { cost = min(cost, previous[cell + 1] + 1) }
                if cell > 0 { cost = min(cost, row[cell - 1] + 1) }
                if i > 1 && j > 1 && q[i - 1] == slice[base + j - 2] && q[i - 2] == slice[base + j - 1] {
                    cost = min(cost, older[cell] + 0.6)
                }
                row[cell] = cost
            }
            if row.min() > limit && previous.min() + 0.6 > limit { return nil }
            older = previous
            previous = row
        }
        let best = previous.min()
        return best <= limit ? best : nil
    }
}
