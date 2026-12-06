import Foundation

enum Token: Equatable {
    case number(Substring), name(Substring), op(Character), end
}

struct Lexer {
    var rest: Substring
    private var count = 0
    var argumentCommas = false
    private(set) var separated = false
    init(_ input: Substring) { rest = input }

    mutating func next() throws -> Token {
        separated = rest.first?.isWhitespace == true
        while rest.first?.isWhitespace == true { rest.removeFirst() }
        guard let first = rest.first else { return .end }
        count += 1
        guard count <= 128 else { throw CalcError.invalid }
        let start = rest.startIndex
        if first.isASCIIDigit || first == "." {
            if rest.hasPrefix("0x") || rest.hasPrefix("0X") || rest.hasPrefix("0b") || rest.hasPrefix("0o") {
                rest.removeFirst(2)
                while rest.first?.isHexDigit == true { rest.removeFirst() }
            } else {
                var digits = 0, fraction = false
                while rest.first?.isASCIIDigit == true { digits += 1; rest.removeFirst() }
                // European thousands dots only when followed by a decimal comma.
                let euro = !argumentCommas && rest.first == "." && rest.dropFirst().prefix(while: { $0.isASCIIDigit || $0 == "." }).count >= 3
                    && rest.dropFirst().drop(while: { $0.isASCIIDigit || $0 == "." }).first == ","
                if first != "0", digits > 0, digits <= 3 {
                    while let sep = rest.first, sep == " " || (sep == "," && !argumentCommas) || (sep == "." && euro) {
                        let after = rest.dropFirst()
                        let group = after.prefix(3)
                        guard group.count == 3, group.allSatisfy(\.isASCIIDigit), after.dropFirst(3).first?.isASCIIDigit != true else { break }
                        rest.removeFirst(4)
                        if euro && sep == "," { fraction = true; break }
                    }
                }
                if !fraction, rest.first == "." || (!argumentCommas && rest.first == "," && rest.dropFirst().first?.isASCIIDigit == true) {
                    rest.removeFirst()
                    while rest.first?.isASCIIDigit == true { digits += 1; rest.removeFirst() }
                }
                guard digits > 0 else { throw CalcError.invalid }
                if rest.first == "e" || rest.first == "E" {
                    var after = rest.dropFirst()
                    if after.first == "+" || after.first == "-" { after = after.dropFirst() }
                    if after.first?.isASCIIDigit == true {
                        rest = after.drop(while: \.isASCIIDigit)
                    }
                }
            }
            return .number(rest.base[start..<rest.startIndex])
        }
        rest.removeFirst()
        switch first {
        case "×","·","⋅","∗","＊","x","X": return .op("*")
        case "−": return .op("-")
        case "÷": return .op("/")
        case "*" where rest.first == "*": rest.removeFirst(); return .op("^")
        case "-" where rest.first == ">": rest.removeFirst(); return .name("to")
        case "+","-","*","/","%","^","!","(",")",",","=": return .op(first)
        case "'","′": return .name("ft")
        case "\"","″": return .name("in")
        case "$","€","£","¥","₩": return .name(rest.base[start..<rest.startIndex])
        default:
            guard first.isLetter || first == "°" else { throw CalcError.invalid }
            while let ch = rest.first, ch.isLetter || ch == "_" || ch.isASCIIDigit { rest.removeFirst() }
            return .name(rest.base[start..<rest.startIndex])
        }
    }

    static func magnitude(_ raw: Substring) throws -> Magnitude {
        if raw.hasPrefix("0x") || raw.hasPrefix("0X") || raw.hasPrefix("0b") || raw.hasPrefix("0o") {
            let radix = raw.hasPrefix("0b") ? 2 : raw.hasPrefix("0o") ? 8 : 16
            guard let value = UInt64(raw.dropFirst(2), radix: radix) else { throw CalcError.invalid }
            return .decimal(Decimal(value))
        }
        // Parse the significand in base ten. The common case fits in a UInt64
        // and needs neither a normalized string nor an NSNumber.
        let bytes = raw.utf8
        let comma = bytes.lastIndex(of: 44)
        let dot = bytes.firstIndex(of: 46)
        let commaFraction = comma.map { comma in
            if let dot, dot < comma { return true }
            let tail = bytes[bytes.index(after: comma)...].prefix { (48...57).contains($0) }
            return bytes.first == 48 || tail.count != 3 || bytes.prefix { (48...57).contains($0) }.count > 3
        } ?? false
        var small: UInt64 = 0, large: Decimal?
        var fractional = false, decimals = 0, exponent = 0, negativeExponent = false, inExponent = false
        for byte in bytes {
            switch byte {
            case 48...57:
                let digit = UInt64(byte - 48)
                if inExponent {
                    exponent = min(1000, exponent * 10 + Int(digit))
                } else {
                    if let value = large {
                        let next = value * 10 + Decimal(digit)
                        if next.isNaN { throw CalcError.invalid }
                        large = next
                    } else if small <= (UInt64.max - digit) / 10 {
                        small = small * 10 + digit
                    } else {
                        large = Decimal(small) * 10 + Decimal(digit)
                    }
                    if fractional { decimals += 1 }
                }
            case 44: if commaFraction { fractional = true }
            case 46: if !commaFraction || comma == nil { fractional = true }
            case 69, 101: inExponent = true
            case 45: negativeExponent = true
            default: break
            }
        }
        let power = (negativeExponent ? -exponent : exponent) - decimals
        let significand = large ?? Decimal(small)
        if (-128...127).contains(power) {
            let d = Decimal(sign: .plus, exponent: power, significand: significand)
            if !d.isNaN, d != 0 || significand == 0 { return .decimal(d) }
        }
        return try .finite(NSDecimalNumber(decimal: significand).doubleValue * pow(10, Double(power)))

    }
}

extension Character {
    fileprivate var isASCIIDigit: Bool { isASCII && isNumber }
}
