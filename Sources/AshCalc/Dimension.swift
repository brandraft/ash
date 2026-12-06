import Foundation

struct Dimension: Sendable, Equatable {
    // Length, mass, time, current, temperature, amount, information, money.
    private let packed: UInt64
    init(_ l: Int8 = 0, _ m: Int8 = 0, _ t: Int8 = 0, _ i: Int8 = 0,
         _ k: Int8 = 0, _ n: Int8 = 0, _ b: Int8 = 0, _ money: Int8 = 0) {
        packed = UInt64(UInt8(bitPattern: l)) | UInt64(UInt8(bitPattern: m)) << 8
            | UInt64(UInt8(bitPattern: t)) << 16 | UInt64(UInt8(bitPattern: i)) << 24
            | UInt64(UInt8(bitPattern: k)) << 32 | UInt64(UInt8(bitPattern: n)) << 40
            | UInt64(UInt8(bitPattern: b)) << 48 | UInt64(UInt8(bitPattern: money)) << 56
    }
    private init(packed: UInt64) { self.packed = packed }
    static let scalar = Dimension()
    static let temperature = Dimension(0, 0, 0, 0, 1)
    static let money = Dimension(0, 0, 0, 0, 0, 0, 0, 1)

    func adding(_ other: Self, times power: Int = 1) throws -> Self {
        guard (-128...128).contains(power) else { throw CalcError.invalid }
        var result: UInt64 = 0
        for shift in stride(from: 0, to: 64, by: 8) {
            let a = Int(Int8(truncatingIfNeeded: packed >> shift))
            let b = Int(Int8(truncatingIfNeeded: other.packed >> shift))
            guard let exponent = Int8(exactly: a + b * power) else { throw CalcError.invalid }
            result |= UInt64(UInt8(bitPattern: exponent)) << shift
        }
        return Self(packed: result)
    }
}

enum CalcError: Error { case invalid }

/// Decimal keeps typed base-ten values exact. Values outside its exponent range
/// and transcendental functions use a finite Double.
enum Magnitude: Sendable {
    case decimal(Decimal)
    case real(Double)

    static let one = Self.decimal(1)
    var double: Double {
        switch self {
        case .decimal(let d): NSDecimalNumber(decimal: d).doubleValue
        case .real(let x): x
        }
    }
    static func finite(_ x: Double) throws -> Self {
        guard x.isFinite else { throw CalcError.invalid }
        return .real(x)
    }
    func applying(_ op: Character, _ other: Self) throws -> Self {
        if case .decimal(var a) = self, case .decimal(var b) = other {
            var result = Decimal()
            let error: Decimal.CalculationError
            switch op {
            case "+": error = NSDecimalAdd(&result, &a, &b, .plain)
            case "-": error = NSDecimalSubtract(&result, &a, &b, .plain)
            case "*": error = NSDecimalMultiply(&result, &a, &b, .plain)
            case "/", "%":
                guard b != 0 else { throw CalcError.invalid }
                error = NSDecimalDivide(&result, &a, &b, .plain)
                if op == "%", error == .noError || error == .lossOfPrecision {
                    var whole = Decimal()
                    NSDecimalRound(&whole, &result, 0, result < 0 ? .up : .down)
                    return .decimal(a - whole * b)
                }
            default: throw CalcError.invalid
            }
            if error == .noError || error == .lossOfPrecision { return .decimal(result) }
        }
        let a = double, b = other.double
        switch op {
        case "+": return try .finite(a + b)
        case "-": return try .finite(a - b)
        case "*": return try .finite(a * b)
        case "/": return try .finite(a / b)
        case "%": return try .finite(a.truncatingRemainder(dividingBy: b))
        default: throw CalcError.invalid
        }
    }
}
