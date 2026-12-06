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

/// A name prepared for matching once, when the catalog is built.
public struct SearchKey: Sendable {
    /// Lowercased, diacritics folded, letters and digits only: "Wi-Fi" → "wifi".
    let compact: [UInt8]
    /// Word boundaries in `compact`, split on spaces, punctuation, camelCase
    /// and letter/digit changes: "QuickTime Player" → quick|time|player.
    let wordStarts: [Int]

    public init(_ name: String) {
        var compact: [UInt8] = []
        var starts: [Int] = []
        var previous: Character?
        for ch in name {
            guard ch.isLetter || ch.isNumber else { previous = nil; continue }
            let newWord: Bool
            if let p = previous {
                newWord = (p.isLowercase && ch.isUppercase) || (p.isNumber != ch.isNumber)
            } else {
                newWord = true
            }
            let folded = SearchKey.fold(String(ch))
            if newWord, !folded.isEmpty { starts.append(compact.count) }
            compact += folded
            previous = ch
        }
        self.compact = compact
        self.wordStarts = starts
    }

    static func fold(_ s: String) -> [UInt8] {
        let folded = s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        return Array(folded.lowercased().utf8)
    }
}

/// A query prepared once per keystroke.
public struct Query: Sendable {
    let compact: [UInt8]
    /// Where the user put spaces: "screen sh" must split as screen|sh.
    let breaks: [Int]

    public init(_ text: String) {
        var compact: [UInt8] = []
        var breaks: [Int] = []
        for word in text.split(whereSeparator: { !($0.isLetter || $0.isNumber) }) {
            if !compact.isEmpty { breaks.append(compact.count) }
            compact += SearchKey.fold(String(word))
        }
        self.compact = compact
        self.breaks = breaks
    }

    public var isEmpty: Bool { compact.isEmpty }
}

public enum Matcher {
    public static func match(_ query: Query, _ key: SearchKey) -> Match? {
        let q = query.compact, s = key.compact
        guard !q.isEmpty, !s.isEmpty else { return nil }
        // Spaces the user typed have to fall between words of the name.
        let aligned = query.breaks.allSatisfy(key.wordStarts.contains)
        if aligned, q == s { return Match(tier: .exact, quality: 1) }
        if aligned, q.count < s.count, s.starts(with: q) {
            return Match(tier: .prefix, quality: Double(q.count) / Double(s.count))
        }
        if let chunks = wordChunks(q, query.breaks, s, key.wordStarts) {
            return Match(tier: .wordChunks, quality: chunks)
        }
        if q.count >= 2, let at = find(q, in: s) {
            return Match(tier: .substring, quality: 1 - Double(at) / Double(s.count))
        }
        // Scattered letters only count when the first one starts a word;
        // otherwise nearly every long name matches every short query.
        if let run = key.wordStarts.filter({ s[$0] == q[0] }).compactMap({ subsequence(q, s, from: $0) }).max() {
            return Match(tier: .subsequence, quality: run)
        }
        if q.count >= 4, key.wordStarts.contains(where: { oneEditFromPrefix(q, Array(s[$0...])) }) {
            return Match(tier: .typo, quality: Double(q.count) / Double(s.count + 1))
        }
        return nil
    }

    /// The query, split into pieces, where each piece starts a word in order:
    /// "vsc" → Visual Studio Code, "actmon" → Activity Monitor, "chrome" → Google
    /// Chrome. Words may be skipped. Fewer pieces and fewer skipped words score
    /// higher, so "code" (one piece) beats "c-o-d-e" spread over four words.
    static func wordChunks(_ q: [UInt8], _ breaks: [Int], _ s: [UInt8], _ starts: [Int]) -> Double? {
        var best: Double?
        // (query position, word index, pieces so far, words skipped so far)
        func search(_ qi: Int, _ wi: Int, _ pieces: Int, _ skipped: Int) {
            // Scores only fall as pieces and skips grow, so stop once beaten.
            let ceiling = 1 / Double(max(pieces, 1)) - 0.05 * Double(skipped)
            if let best, ceiling <= best { return }
            if qi == q.count {
                best = ceiling
                return
            }
            guard wi < starts.count else { return }
            let start = starts[wi]
            let end = wi + 1 < starts.count ? starts[wi + 1] : s.count
            // A piece never runs across a space the user typed.
            let limit = breaks.first { $0 > qi } ?? q.count
            var k = 0
            while qi + k < limit, start + k < end, q[qi + k] == s[start + k] { k += 1 }
            // Longest piece first: it is almost always the best split.
            var take = k
            while take >= 1 {
                search(qi + take, wi + 1, pieces + 1, skipped)
                take -= 1
            }
            search(qi, wi + 1, pieces, skipped + 1)
        }
        search(0, 0, 0, 0)
        guard let best else { return nil }
        return max(0, min(1, best))
    }

    static func find(_ q: [UInt8], in s: [UInt8]) -> Int? {
        guard q.count <= s.count else { return nil }
        for i in 0...(s.count - q.count) where s[i] == q[0] {
            if s[i..<(i + q.count)].elementsEqual(q) { return i }
        }
        return nil
    }

    /// Letters in order with gaps: "safri" → safari. Quality rewards letters
    /// that sit next to each other in the name.
    static func subsequence(_ q: [UInt8], _ s: [UInt8], from start: Int) -> Double? {
        var si = start, adjacent = 0, last = -2
        for c in q {
            while si < s.count, s[si] != c { si += 1 }
            guard si < s.count else { return nil }
            if si == last + 1 { adjacent += 1 }
            last = si
            si += 1
        }
        return q.count > 1 ? Double(adjacent) / Double(q.count - 1) : 0
    }

    /// One substitution, insertion, deletion or swap away from the start of
    /// the name: "chorme" → chrome, "saffari" → safari.
    static func oneEditFromPrefix(_ q: [UInt8], _ s: [UInt8]) -> Bool {
        guard s.count >= q.count - 1 else { return false }
        for len in max(1, q.count - 1)...min(s.count, q.count + 1) {
            if distanceAtMostOne(q, Array(s[0..<len])) { return true }
        }
        return false
    }

    static func distanceAtMostOne(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        if abs(a.count - b.count) > 1 { return false }
        var i = 0
        while i < a.count, i < b.count, a[i] == b[i] { i += 1 }
        if i == a.count || i == b.count { return abs(a.count - b.count) <= 1 }
        if a.count == b.count {
            if a[(i + 1)...].elementsEqual(b[(i + 1)...]) { return true }
            return i + 1 < a.count && a[i] == b[i + 1] && a[i + 1] == b[i]
                && a[(i + 2)...].elementsEqual(b[(i + 2)...])
        }
        return a.count > b.count
            ? a[(i + 1)...].elementsEqual(b[i...])
            : a[i...].elementsEqual(b[(i + 1)...])
    }
}
