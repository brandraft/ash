import Foundation

public struct Calculator: Sendable {
    let rates: [String: Decimal]
    /// Money is written as this locale writes it, and an amount on its own
    /// is converted to the currency of its region, as Spotlight does.
    let locale: Locale
    private let localCode: String?
    private let localSymbol: String?

    public init?(ratesXML: String?, useFallbackRates: Bool = false, locale: Locale = .current) {
        let supplied = ratesXML.map(ExchangeRates.parse) ?? [:]
        rates = supplied.isEmpty && useFallbackRates ? ExchangeRates.parse(ExchangeRates.bundledFallbackXML) : supplied
        self.locale = locale
        localCode = locale.currency?.identifier
        localSymbol = locale.currencySymbol
    }

    func unit(_ name: Substring, preferred: Dimension? = nil) -> UnitValue? {
        if let physical = UnitRegistry.unit(name, preferred: preferred) { return physical }
        return currency(code(for: name))
    }

    private static let symbols: [Substring: String] = ["€": "EUR", "$": "USD", "£": "GBP", "¥": "JPY", "₩": "KRW"]
    /// Names people type for the most used currencies, as in "100 yen".
    private static let names: [String: Substring] = ["dollar": "$", "dollars": "$", "euro": "€", "euros": "€", "yen": "JPY"]

    /// A symbol, or a dollar, is the region's own currency where the region
    /// writes its money with that symbol, like $ in Canada. Elsewhere $ is
    /// the US dollar.
    private func code(for typed: Substring) -> String {
        let name = Self.names[typed.lowercased()] ?? typed
        if let usual = Self.symbols[name] {
            if let localCode, localSymbol == String(name), rates[localCode] != nil { return localCode }
            return usual
        }
        return name.uppercased()
    }

    func currency(_ code: String) -> UnitValue? {
        guard let rate = rates[code] else { return nil }
        let symbol = ["EUR":"€", "USD":"$", "GBP":"£", "JPY":"¥", "KRW":"₩", "HUF":"Ft", "IDR":"Rp"][code] ?? code
        let places = ["JPY","KRW","IDR","ISK","HUF"].contains(code) ? 0 : ["BHD","OMR"].contains(code) ? 3 : 2
        return UnitValue(symbol: symbol, dimension: .money, currencyRate: rate, places: places, currencyCode: code)
    }

    /// The region's currency, when there is a rate for it.
    var localCurrency: UnitValue? { localCode.flatMap(currency) }

    public func evaluate(_ raw: String) -> String? {
        guard raw.utf8.prefix(257).count <= 256 else { return nil }
        let text = raw.drop(while: \.isWhitespace)
        guard let first = text.first else { return nil }
        if text.contains(" "), first.isLetter || text.contains("m ") || text.contains("M ") {
            if let date = DateTimeEvaluator.evaluate(raw.trimmingCharacters(in: .whitespacesAndNewlines)) { return date }
        }
        if text.contains("-"), text.contains(/\b[12][0-9]{3}-(?:0[1-9]|1[0-2])-(?:0[1-9]|[12][0-9]|3[01])\b/) { return nil }
        do {
            var parser = try Evaluator(text[...], calculator: self)
            return try parser.run()
        } catch { return nil }
    }
}

private struct Quantity {
    var value: Magnitude
    var unit: UnitValue?
    var percentage = false
    var bareUnit = false
    var luminous: Int8 { unit?.luminous ?? 0 }
    var dimension: Dimension { unit?.dimension ?? .scalar }

    func converted(to target: UnitValue?) throws -> Magnitude {
        guard dimension == (target?.dimension ?? .scalar), luminous == (target?.luminous ?? 0) else { throw CalcError.invalid }
        if let a = unit?.currencyRate, let b = target?.currencyRate {
            if a == b { return value }
            return try value.applying("*", .decimal(b)).applying("/", .decimal(a))
        }
        // Foundation's decimal division can round the Fahrenheit scale to 1
        // when aligning it with a very large temperature.
        var number = dimension == .temperature && abs(value.double) >= 1e15 ? Magnitude.real(value.double) : value
        if let u = unit {
            if u.offset != 0 { number = try number.applying("+", .decimal(u.offset)) }
            if u.scale != 1 { number = try number.applying("*", .decimal(u.scale)) }
        }
        if let u = target {
            if u.scale != 1 { number = try number.applying("/", .decimal(u.scale)) }
            if u.offset != 0 { number = try number.applying("-", .decimal(u.offset)) }
        }
        return number
    }

    func applying(_ op: Character, _ rhs: Self) throws -> Self {
        switch op {
        case "+", "-", "%":
            let other = try rhs.percentage && op != "%" ? value.applying("*", rhs.value) : rhs.converted(to: unit)
            return Self(value: try value.applying(op, other), unit: unit)
        case "*", "/":
            if rhs.unit == nil { return Self(value: try value.applying(op, rhs.value), unit: unit) }
            if op == "*", unit == nil { return Self(value: try value.applying(op, rhs.value), unit: rhs.unit) }
            guard unit?.offset ?? 0 == 0, rhs.unit?.offset ?? 0 == 0,
                  dimension != .money, rhs.dimension != .money else { throw CalcError.invalid }
            let sign = op == "*" ? 1 : -1
            let d = try dimension.adding(rhs.dimension, times: sign)
            guard let light = Int8(exactly: Int(luminous) + sign * Int(rhs.luminous)) else { throw CalcError.invalid }
            let scale = try Magnitude.decimal(unit?.scale ?? 1).applying(op, .decimal(rhs.unit?.scale ?? 1))
            let result = try value.applying(op, rhs.value)
            if d == .scalar && light == 0 { return Self(value: try result.applying("*", scale)) }
            guard case .decimal(let factor) = scale, factor > 0 else { throw CalcError.invalid }
            let symbol = (unit?.symbol ?? "1") + String(op) + (rhs.unit?.symbol ?? "1")
            return Self(value: result, unit: UnitValue(symbol: symbol, dimension: d, scale: factor, luminous: light))
        case "^":
            guard rhs.unit == nil else { throw CalcError.invalid }
            let power = rhs.value.double
            let result = try Magnitude.finite(pow(value.double, power))
            guard let u = unit else { return Self(value: result) }
            guard let n = Int(exactly: power), (-128...128).contains(n), u.offset == 0, u.currencyRate == nil else { throw CalcError.invalid }
            let d = try Dimension.scalar.adding(dimension, times: n)
            if n == 0 { return Self(value: .one) }
            guard let light = Int8(exactly: Int(luminous) * n) else { throw CalcError.invalid }
            guard let scale = Decimal(string: String(pow(NSDecimalNumber(decimal: u.scale).doubleValue, power))), scale > 0 else { throw CalcError.invalid }
            return Self(value: result, unit: UnitValue(symbol: u.symbol + "^" + String(n), dimension: d, scale: scale, luminous: light))
        default: throw CalcError.invalid
        }
    }
}

private struct Evaluator {
    var lexer: Lexer
    var token: Token
    let calculator: Calculator
    var steps = 0
    var calculated = false
    var lastWasGroup = false

    init(_ input: Substring, calculator: Calculator) throws {
        self.calculator = calculator
        var cursor = Lexer(input)
        token = try cursor.next()
        lexer = cursor
    }

    mutating func advance() throws {
        steps += 1
        guard steps <= 256 else { throw CalcError.invalid }
        token = try lexer.next()
    }

    mutating func run() throws -> String {
        var quantity = try expression(0, depth: 1)
        if token == .name("in") || token == .name("to") {
            try advance()
            guard case .name(let name) = token else { throw CalcError.invalid }
            if ["hex","bin","oct","dec"].contains(name) {
                guard quantity.unit == nil else { throw CalcError.invalid }
                try advance()
                try finish()
                return try NumberFormat.integer(quantity.value, base: name)
            }
            var target = try targetUnit(name, preferred: quantity.dimension)
            // The short symbols C, F and pt also have electrical or length meanings.
            let shortTemperatures = (name == "F" && quantity.unit?.symbol == "C")
                || (name == "C" && quantity.unit?.symbol == "F")
            if target.dimension == .temperature || quantity.dimension == .temperature || shortTemperatures {
                if quantity.unit?.symbol == "F" { quantity.unit = UnitRegistry.fahrenheit }
                if quantity.unit?.symbol == "C" { quantity.unit = UnitRegistry.celsius }
                if target.symbol == "F" { target = UnitRegistry.fahrenheit }
                if target.symbol == "C" { target = UnitRegistry.celsius }
            }
            if quantity.unit?.symbol == "pt" && target.dimension == Dimension(3) { quantity.unit = UnitRegistry.base("pint") }
            quantity = Quantity(value: try quantity.converted(to: target), unit: target)
            calculated = true
        }
        try finish()
        // An amount alone, like "$100" or "50 €", becomes the region's money.
        if !calculated, let code = quantity.unit?.currencyCode, let local = calculator.localCurrency, local.currencyCode != code {
            quantity = Quantity(value: try quantity.converted(to: local), unit: local)
            calculated = true
        }
        guard calculated else { throw CalcError.invalid }
        return try NumberFormat.render(quantity.value, unit: quantity.unit, locale: calculator.locale)
    }

    mutating func finish() throws {
        if token == .op("=") { try advance() }
        guard token == .end else { throw CalcError.invalid }
    }

    mutating func targetUnit(_ name: Substring, preferred: Dimension) throws -> UnitValue {
        guard let unit = calculator.unit(name, preferred: preferred) else { throw CalcError.invalid }
        try advance()
        var q = try unitFactor(unit)
        while case .op(let op) = token, op == "*" || op == "/" {
            try advance()
            guard case .name(let name) = token, let factor = calculator.unit(name) else { throw CalcError.invalid }
            try advance()
            q = try q.applying(op, unitFactor(factor))
        }
        guard let target = q.unit else { throw CalcError.invalid }
        return target
    }

    // The name has been consumed. An exponent here belongs to this unit alone.
    mutating func unitFactor(_ unit: UnitValue) throws -> Quantity {
        let factor = Quantity(value: .one, unit: unit, bareUnit: true)
        guard token == .op("^") else { return factor }
        try advance()
        let negative = token == .op("-")
        if negative { try advance() }
        guard case .number(let raw) = token, let n = Int(raw), n <= 128 else { throw CalcError.invalid }
        try advance()
        var powered = try factor.applying("^", Quantity(value: .decimal(Decimal(negative ? -n : n))))
        powered.bareUnit = true
        return powered
    }

    mutating func expression(_ minimum: Int, depth: Int) throws -> Quantity {
        guard depth <= 32 else { throw CalcError.invalid }
        var left = try primary(depth)
        var grouped = lastWasGroup
        while let step = try infix(left: &left, grouped: grouped, minimum: minimum) {
            switch step {
            case .postfix: continue
            case .binary(let op, let rightBinding, let consume):
                if consume { try advance() }
                let rhs = try expression(rightBinding, depth: depth + 1)
                if op == "′", rhs.unit?.symbol != "in" { throw CalcError.invalid }
                left = try left.applying(op == "′" ? "+" : op, rhs)
                grouped = false
                if !rhs.bareUnit || (op != "*" && op != "/") { calculated = true }
            }
        }
        return left
    }

    enum Step { case postfix, binary(Character, Int, Bool) }

    mutating func infix(left: inout Quantity, grouped: Bool, minimum: Int) throws -> Step? {
        var op: Character, strength: Int
        var right: Int? = nil
        var consume = true
        switch token {
        case .op("!") where minimum <= 40:
            guard left.unit == nil else { throw CalcError.invalid }
            left = Quantity(value: try Self.factorial(left.value.double))
            calculated = true
            try advance()
            return .postfix
        case .op("%"):
            var peek = lexer
            let next = try peek.next()
            let binary: Bool
            switch next {
            case .number, .op("("): binary = true
            case .name(let name):
                binary = name != "of" && (Self.constant(name) != nil || (try? peek.next()) == .op("("))
            case .op("-"): binary = lexer.separated && peek.rest.first?.isNumber == true
            default: binary = false
            }
            if binary { op = "%"; strength = 20 }
            else {
                guard minimum <= 40 else { return nil }
                left.value = try left.value.applying("/", .decimal(100))
                left.percentage = true
                calculated = true
                try advance()
                return .postfix
            }
        case .op("+"): op = "+"; strength = 10
        case .op("-"): op = "-"; strength = 10
        case .op("*"), .name("of"): op = "*"; strength = 20
        case .op("/"):
            op = "/"; strength = 20
            // "1/2 cup" is half a cup, not one per two cups: dividing a plain
            // number by a number takes just that number, and the unit after it
            // goes to the quotient. "10/2/4 cup" stays left to right.
            if left.unit == nil {
                var peek = lexer
                if case .number = try peek.next(), case .name(let name) = try peek.next(), calculator.unit(name) != nil {
                    right = 26
                }
            }
        case .op("^"): op = "^"; strength = 30
        case .op("("): op = "*"; strength = 20; consume = false
        case .name(let name):
            if name == "to" { return nil }
            if name == "in" {
                var peek = lexer
                if case .name(let target) = try peek.next(), target != "to" && target != "in" { return nil }
            }
            if (name == "M" || name == "k"), !lexer.separated, left.unit == nil {
                var peek = lexer
                let next = try peek.next()
                if name == "M" || next != .name("to") && next != .name("in") {
                    left.value = try left.value.applying("*", .decimal(name == "M" ? 1_000_000 : 1000))
                    try advance()
                    return .postfix
                }
            }
            if left.unit == nil, let u = calculator.unit(name) {
                guard minimum <= 25 else { return nil }
                try advance()
                left.unit = try unitFactor(u).unit
                return .postfix
            }
            guard Self.constant(name) != nil else { return nil }
            op = "*"; strength = 20; consume = false
        case .number where left.unit?.symbol == "ft": op = "′"; strength = 10; consume = false
        case .number where grouped: op = "*"; strength = 20; consume = false
        default: return nil
        }
        guard strength >= minimum else { return nil }
        return .binary(op, right ?? strength + (op == "^" ? 0 : 1), consume)
    }

    mutating func primary(_ depth: Int) throws -> Quantity {
        lastWasGroup = false
        switch token {
        case .number(let raw):
            try advance()
            return Quantity(value: try Lexer.magnitude(raw))
        case .op("-"):
            try advance()
            var q = try expression(30, depth: depth + 1)
            q.value = try q.value.applying("*", .decimal(-1))
            return q
        case .op("("):
            try advance()
            let q = try expression(0, depth: depth + 1)
            guard token == .op(")") else { throw CalcError.invalid }
            try advance()
            lastWasGroup = true
            return q
        case .name(let name):
            try advance()
            if let c = Self.constant(name) { return Quantity(value: .real(c)) }
            if token == .op("(") { return try function(name, depth: depth) }
            guard let u = calculator.unit(name) else { throw CalcError.invalid }
            if u.currencyRate != nil, case .number(let raw) = token {
                try advance()
                return Quantity(value: try Lexer.magnitude(raw), unit: u)
            }
            return try unitFactor(u)
        default: throw CalcError.invalid
        }
    }

    static func constant(_ name: Substring) -> Double? {
        switch name {
        case "pi","π": .pi
        case "e": exp(1)
        case "tau","τ": 2 * .pi
        case "phi": (1 + sqrt(5)) / 2
        default: nil
        }
    }
    /// Zero when `value` is within rounding error of it for an argument of size
    /// `x`. Only tiny values: for a huge angle the bound would swallow real ones.
    static func snapped(_ value: Double, _ x: Double) -> Double {
        abs(value) < 1e-15 * abs(x) && abs(value) < 1e-9 ? 0 : value
    }

    static func factorial(_ x: Double) throws -> Magnitude {
        guard let n = Int(exactly: x), (0...170).contains(n) else { throw CalcError.invalid }
        if n <= 20 {
            var product: UInt64 = 1
            if n >= 2 { for i in 2...n { product *= UInt64(i) } }
            return .decimal(Decimal(product))
        }
        var product = 1.0
        if n >= 2 { for i in 2...n { product *= Double(i) } }
        return .real(product)
    }

    mutating func function(_ name: Substring, depth: Int) throws -> Quantity {
        let arity = name == "hypot3" ? 3 : ["mod","atan2","hypot2"].contains(name) ? 2 : 1
        let outer = lexer.argumentCommas
        lexer.argumentCommas = arity > 1
        try advance()
        let arg = try expression(0, depth: depth + 1)
        guard arg.dimension == .scalar else { throw CalcError.invalid }
        let x = try arg.converted(to: nil).double
        var y = Quantity(value: .one), z = 0.0
        if arity >= 2 {
            guard token == .op(",") else { throw CalcError.invalid }
            try advance()
            y = try expression(0, depth: depth + 1)
            guard y.unit == nil else { throw CalcError.invalid }
        }
        if arity == 3 {
            guard token == .op(",") else { throw CalcError.invalid }
            try advance()
            let third = try expression(0, depth: depth + 1)
            guard third.unit == nil else { throw CalcError.invalid }
            z = third.value.double
        }
        guard token == .op(")") else { throw CalcError.invalid }
        lexer.argumentCommas = outer
        try advance()
        calculated = true
        lastWasGroup = true
        return try Self.applyFunction(name, arg, x, y, z)
    }

    static func applyFunction(_ name: Substring, _ arg: Quantity, _ x: Double, _ y: Quantity, _ z: Double) throws -> Quantity {
        let result: Double
        switch name {
        case "abs": result = abs(x)
        case "sqrt": result = sqrt(x)
        case "cbrt": result = cbrt(x)
        case "sqr": result = x * x
        case "exp": result = exp(x)
        case "ln": result = log(x)
        case "log", "log10": result = log10(x)
        case "log2": result = log2(x)
        // sin(pi) is 1.2e-16 in floating point; show the 0 people expect.
        case "sin": result = snapped(sin(x), x)
        case "cos": result = snapped(cos(x), x)
        case "tan":
            guard snapped(cos(x), x) != 0 else { throw CalcError.invalid }
            result = snapped(tan(x), x)
        case "asin": result = asin(x)
        case "acos": result = acos(x)
        case "atan": result = atan(x)
        case "atan2": result = atan2(x, y.value.double)
        case "sinh": result = sinh(x)
        case "cosh": result = cosh(x)
        case "tanh": result = tanh(x)
        case "asinh": result = asinh(x)
        case "acosh": result = acosh(x)
        case "atanh": result = atanh(x)
        case "round": result = x.rounded()
        case "floor": result = floor(x)
        case "ceil": result = ceil(x)
        case "trunc": result = trunc(x)
        case "fract": result = x - trunc(x)
        case "gamma": result = tgamma(x)
        case "factorial": return Quantity(value: try Self.factorial(x))
        case "mod": return try arg.applying("%", y)
        case "hypot2": result = hypot(x, y.value.double)
        case "hypot3": result = hypot(hypot(x, y.value.double), z)
        default: throw CalcError.invalid
        }
        return Quantity(value: try .finite(result))
    }
}
