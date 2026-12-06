import AshCatalog
import Foundation

struct WordStarts: Sendable, Sequence {
    var bits: UInt64 = 0
    var overflow: [UInt16] = []
    mutating func insert(_ i: Int) {
        if i < 64 { bits |= 1 << i }
        else if let at = UInt16(exactly: i) { overflow.append(at) }
    }
    func has(_ i: Int) -> Bool {
        i < 64 ? bits & (1 << i) != 0 : UInt16(exactly: i).map(overflow.contains) == true
    }
    struct Iterator: IteratorProtocol {
        var bits: UInt64
        var tail: IndexingIterator<[UInt16]>
        mutating func next() -> Int? {
            if bits == 0 { return tail.next().map(Int.init) }
            let i = bits.trailingZeroBitCount
            bits &= bits - 1
            return i
        }
    }
    func makeIterator() -> Iterator { Iterator(bits: bits, tail: overflow.makeIterator()) }
}

func letterMask(_ bytes: [UInt8]) -> UInt64 {
    bytes.reduce(0) { mask, b in
        switch b {
        case 97...122: mask | (1 << (b - 97))
        case 48...57: mask | (1 << (26 + b - 48))
        case 128...255: mask | (1 << 63)
        default: mask
        }
    }
}

public struct SearchKey: Sendable {
    let compact: [UInt8]
    let starts: WordStarts
    let mask: UInt64

    public init(_ text: String) {
        var bytes: [UInt8] = [], words = WordStarts()
        if text.utf8.allSatisfy({ $0 < 128 }) {
            var previous = 0
            for b in text.utf8 {
                let kind: Int
                switch b {
                case 48...57: kind = 1
                case 65...90: kind = 2
                case 97...122: kind = 3
                default: previous = 0; continue
                }
                if previous == 0 || (kind == 1) != (previous == 1) || (kind == 2 && previous == 3) {
                    words.insert(bytes.count)
                }
                bytes.append(kind == 2 ? b + 32 : b)
                previous = kind
            }
        } else {
            var previous: Character?
            for ch in text {
                guard ch.isLetter || ch.isNumber else { previous = nil; continue }
                if previous == nil || (previous?.isLowercase == true && ch.isUppercase) || previous?.isNumber != ch.isNumber {
                    words.insert(bytes.count)
                }
                let folded = String(ch).folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
                bytes.append(contentsOf: folded.lowercased().utf8)
                previous = ch
            }
        }
        compact = bytes
        starts = words
        mask = letterMask(bytes)
    }
}

public struct Query: Sendable {
    public let compact: [UInt8]
    let breaks: [Int]
    let mask: UInt64
    public init(_ text: String) {
        var bytes: [UInt8] = [], boundaries: [Int] = []
        for word in text.split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
            if !bytes.isEmpty { boundaries.append(bytes.count) }
            bytes += SearchKey(String(word)).compact
        }
        compact = bytes
        breaks = boundaries
        mask = letterMask(bytes)
    }
    public var isEmpty: Bool { compact.isEmpty }
}

public struct SearchIndex: Sendable {
    public let items: [Launchable]
    var bytes: [UInt8] = []
    var offset: [UInt32] = [], length: [UInt16] = []
    var charMask: [UInt64] = [], wordStartBits: [UInt64] = []
    var overflow: [Int: [UInt16]] = [:]
    var itemIndex: [UInt32] = [], aliasWeight: [Float] = []
    var nameLength: [Int] = []

    public init(_ items: [Launchable]) {
        self.items = items
        for (i, item) in items.enumerated() {
            nameLength.append(item.name.count)
            append(item.name, item: i, weight: 0)
            for alias in item.aliases { append(alias, item: i, weight: 0.2) }
            for term in item.searchTerms { append(term, item: i, weight: 1.2) }
        }
    }

    private mutating func append(_ name: String, item: Int, weight: Float) {
        let key = SearchKey(name)
        guard !key.compact.isEmpty, let size = UInt16(exactly: key.compact.count),
              let start = UInt32(exactly: bytes.count), let id = UInt32(exactly: item) else { return }
        if !key.starts.overflow.isEmpty { overflow[length.count] = key.starts.overflow }
        bytes += key.compact
        offset.append(start)
        length.append(size)
        charMask.append(key.mask)
        wordStartBits.append(key.starts.bits)
        itemIndex.append(id)
        aliasWeight.append(weight)
    }
}
