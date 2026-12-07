import Foundation

enum NumberFormat {
    static func integer(_ value: Magnitude, base: Substring) throws -> String {
        let magnitude: UInt64, negative: Bool
        switch value {
        case .decimal(let d):
            let absolute = d < 0 ? -d : d
            guard absolute <= Decimal(UInt64.max) else { throw CalcError.invalid }
            magnitude = NSDecimalNumber(decimal: absolute).uint64Value
            guard Decimal(magnitude) == absolute else { throw CalcError.invalid }
            negative = d < 0
        case .real(let x):
            guard let exact = UInt64(exactly: abs(x)) else { throw CalcError.invalid }
            magnitude = exact
            negative = x < 0
        }
        let prefix: String, radix: Int
        switch base {
        case "hex": (prefix, radix) = ("0x", 16)
        case "bin": (prefix, radix) = ("0b", 2)
        case "oct": (prefix, radix) = ("0o", 8)
        default: (prefix, radix) = ("", 10)
        }
        return (negative ? "-" : "") + prefix + String(magnitude, radix: radix)
    }

    /// Money as the locale writes it, like $1,100.55 or 1.100,55 $; any
    /// other number in one fixed style.
    static func render(_ value: Magnitude, unit: UnitValue?, locale: Locale) throws -> String {
        let x = value.double
        guard x.isFinite else { throw CalcError.invalid }
        var number: String
        if let places = unit?.places {
            let exact: Decimal
            if case .decimal(let d) = value { exact = d }
            else if let d = Decimal(string: String(x)), !d.isNaN { exact = d }
            else { throw CalcError.invalid }
            var input = exact, rounded = Decimal()
            NSDecimalRound(&rounded, &input, places, .plain)
            if let code = unit?.currencyCode {
                return rounded.formatted(.currency(code: code).locale(locale).precision(.fractionLength(places)))
            }
            number = NSDecimalNumber(decimal: rounded).stringValue
            if places > 0 {
                if !number.contains(".") { number += "." }
                let digits = number.split(separator: ".", omittingEmptySubsequences: false).last?.count ?? 0
                number += String(repeating: "0", count: max(0, places - digits))
            }
        } else if unit == nil, case .decimal(let d) = value, d.exponent >= 0,
                  abs(d) <= Decimal(sign: .plus, exponent: 20, significand: 1) {
            number = NSDecimalNumber(decimal: d).stringValue
        } else {
            let significant = unit == nil ? 10 : 6
            if x != 0 && ((abs(x) < 1e-6 && unit?.dimension != .temperature) || abs(x) >= 1e15) {
                number = String(format: "%.*g", significant, x)
            } else {
                let magnitude = x == 0 ? 0 : Int(floor(log10(abs(x))))
                let places = unit?.dimension == .temperature ? 4 : max(0, significant - 1 - magnitude)
                number = String(format: "%.*f", places, x)
                if number.contains(".") {
                    while number.last == "0" { number.removeLast() }
                    if number.last == "." { number.removeLast() }
                }
                if number == "-0" { number = "0" }
            }
        }
        if !number.contains("e") {
            let sign = number.first == "-" ? "-" : ""
            let digits = number.dropFirst(sign.count)
            let integer = digits.prefix { $0 != "." }
            if integer.count >= (unit?.places == nil ? 5 : 4) {
                var grouped = sign
                let count = integer.count
                for (i, digit) in integer.enumerated() {
                    if i > 0 && (count - i).isMultiple(of: 3) { grouped.append(",") }
                    grouped.append(digit)
                }
                number = grouped + digits.dropFirst(count)
            }
        }
        return unit.map { number + " " + $0.symbol } ?? number
    }
}
