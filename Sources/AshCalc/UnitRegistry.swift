import Foundation

struct UnitValue: Sendable {
    let symbol: String
    let dimension: Dimension
    var scale: Decimal = 1
    var offset: Decimal = 0
    var currencyRate: Decimal?
    var places: Int?
    var currencyCode: String?
    var luminous: Int8 = 0
}

enum UnitRegistry {
    private static func fixed(_ coefficient: UInt64, _ exponent: Int) -> Decimal {
        Decimal(sign: .plus, exponent: exponent, significand: Decimal(coefficient))
    }

    static func base(_ name: Substring) -> UnitValue? {
        switch name {
        case "m", "meter", "meters", "metre", "metres": UnitValue(symbol: "m", dimension: Dimension(1))
        case "mi", "mile", "miles": UnitValue(symbol: "mi", dimension: Dimension(1), scale: fixed(1609344, -3))
        case "yd", "yard", "yards": UnitValue(symbol: "yd", dimension: Dimension(1), scale: fixed(9144, -4))
        case "ft", "foot", "feet": UnitValue(symbol: "ft", dimension: Dimension(1), scale: fixed(3048, -4))
        case "in", "inch", "inches": UnitValue(symbol: "in", dimension: Dimension(1), scale: fixed(254, -4))
        case "nmi", "nautical_mile": UnitValue(symbol: "nmi", dimension: Dimension(1), scale: 1852)
        case "au": UnitValue(symbol: "au", dimension: Dimension(1), scale: 149597870700)
        case "ly", "lightyear", "lightyears": UnitValue(symbol: "ly", dimension: Dimension(1), scale: 9460730472580800)
        case "pc", "parsec", "parsecs": UnitValue(symbol: "pc", dimension: Dimension(1), scale: 30856775814913673)
        case "pt", "point", "points": UnitValue(symbol: "pt", dimension: Dimension(1), scale: fixed(35277777777777778, -20))
        case "px", "pixel", "pixels": UnitValue(symbol: "px", dimension: Dimension(1), scale: fixed(26458333333333333, -20))
        case "m2": UnitValue(symbol: "m2", dimension: Dimension(2))
        case "km2": UnitValue(symbol: "km2", dimension: Dimension(2), scale: 1000000)
        case "sqft": UnitValue(symbol: "sqft", dimension: Dimension(2), scale: fixed(9290304, -8))
        case "acre", "acres": UnitValue(symbol: "acre", dimension: Dimension(2), scale: fixed(40468564224, -7))
        case "ha", "hectare", "hectares": UnitValue(symbol: "ha", dimension: Dimension(2), scale: 10000)
        case "m3": UnitValue(symbol: "m3", dimension: Dimension(3))
        case "cm3": UnitValue(symbol: "cm3", dimension: Dimension(3), scale: fixed(1, -6))
        case "L", "l", "liter", "litre", "liters", "litres": UnitValue(symbol: "L", dimension: Dimension(3), scale: fixed(1, -3))
        case "gal", "gallon", "gallons": UnitValue(symbol: "gal", dimension: Dimension(3), scale: fixed(3785411784, -12))
        case "qt", "quart", "quarts": UnitValue(symbol: "qt", dimension: Dimension(3), scale: fixed(946352946, -12))
        case "pint", "pints": UnitValue(symbol: "pint", dimension: Dimension(3), scale: fixed(473176473, -12))
        case "cup", "cups": UnitValue(symbol: "cup", dimension: Dimension(3), scale: fixed(2365882365, -13))
        case "floz": UnitValue(symbol: "floz", dimension: Dimension(3), scale: fixed(295735295625, -16))
        case "tbsp", "tbs", "tablespoon", "tablespoons": UnitValue(symbol: "tbsp", dimension: Dimension(3), scale: fixed(1478676478125, -17))
        case "tsp", "teaspoon", "teaspoons": UnitValue(symbol: "tsp", dimension: Dimension(3), scale: fixed(492892159375, -17))
        case "g", "gram", "grams": UnitValue(symbol: "g", dimension: Dimension(0, 1), scale: fixed(1, -3))
        case "t", "tonne", "tonnes": UnitValue(symbol: "t", dimension: Dimension(0, 1), scale: 1000)
        case "lb", "lbs", "LBS", "Lbs", "pound", "pounds": UnitValue(symbol: "lb", dimension: Dimension(0, 1), scale: fixed(45359237, -8))
        case "oz", "ounce", "ounces": UnitValue(symbol: "oz", dimension: Dimension(0, 1), scale: fixed(28349523125, -12))
        case "st", "stone", "stones": UnitValue(symbol: "st", dimension: Dimension(0, 1), scale: fixed(635029318, -8))
        case "ct", "carat", "carats": UnitValue(symbol: "ct", dimension: Dimension(0, 1), scale: fixed(2, -4))
        case "s", "sec", "secs", "second", "seconds": UnitValue(symbol: "s", dimension: Dimension(0, 0, 1))
        case "min", "mins", "minute", "minutes": UnitValue(symbol: "min", dimension: Dimension(0, 0, 1), scale: 60)
        case "h", "hr", "hrs", "hour", "hours": UnitValue(symbol: "h", dimension: Dimension(0, 0, 1), scale: 3600)
        case "d", "day", "days": UnitValue(symbol: "d", dimension: Dimension(0, 0, 1), scale: 86400)
        case "wk", "wks", "week", "weeks": UnitValue(symbol: "wk", dimension: Dimension(0, 0, 1), scale: 604800)
        case "mo", "month", "months": UnitValue(symbol: "mo", dimension: Dimension(0, 0, 1), scale: fixed(2629743768, -3))
        case "yr", "yrs", "year", "years": UnitValue(symbol: "yr", dimension: Dimension(0, 0, 1), scale: fixed(31556925216, -3))
        case "mph": UnitValue(symbol: "mph", dimension: Dimension(1, 0, -1), scale: fixed(44704, -5))
        case "knot", "knots": UnitValue(symbol: "knot", dimension: Dimension(1, 0, -1), scale: fixed(514444444444444444, -18))
        case "km/h", "kph", "kmh": UnitValue(symbol: "km/h", dimension: Dimension(1, 0, -1), scale: fixed(277777777777777778, -18))
        case "bit", "b", "bits": UnitValue(symbol: "bit", dimension: Dimension(0, 0, 0, 0, 0, 0, 1))
        case "B", "byte", "bytes": UnitValue(symbol: "B", dimension: Dimension(0, 0, 0, 0, 0, 0, 1), scale: 8)
        case "bps": UnitValue(symbol: "bps", dimension: Dimension(0, 0, -1, 0, 0, 0, 1))
        case "J", "joule", "joules": UnitValue(symbol: "J", dimension: Dimension(2, 1, -2))
        case "cal", "calorie", "calories": UnitValue(symbol: "cal", dimension: Dimension(2, 1, -2), scale: fixed(4184, -3))
        case "Wh", "wh": UnitValue(symbol: "Wh", dimension: Dimension(2, 1, -2), scale: 3600)
        case "eV", "ev": UnitValue(symbol: "eV", dimension: Dimension(2, 1, -2), scale: fixed(1602176634, -28))
        case "BTU", "btu": UnitValue(symbol: "BTU", dimension: Dimension(2, 1, -2), scale: fixed(105505585262, -8))
        case "W", "watt", "watts": UnitValue(symbol: "W", dimension: Dimension(2, 1, -3))
        case "hp", "horsepower": UnitValue(symbol: "hp", dimension: Dimension(2, 1, -3), scale: fixed(74569987158227022, -14))
        case "N", "newton", "newtons": UnitValue(symbol: "N", dimension: Dimension(1, 1, -2))
        case "lbf": UnitValue(symbol: "lbf", dimension: Dimension(1, 1, -2), scale: fixed(44482216152605, -13))
        case "Pa", "pa", "pascal", "pascals": UnitValue(symbol: "Pa", dimension: Dimension(-1, 1, -2))
        case "bar": UnitValue(symbol: "bar", dimension: Dimension(-1, 1, -2), scale: 100000)
        case "atm": UnitValue(symbol: "atm", dimension: Dimension(-1, 1, -2), scale: 101325)
        case "psi": UnitValue(symbol: "psi", dimension: Dimension(-1, 1, -2), scale: fixed(6894757293168, -9))
        case "mmHg", "mmhg": UnitValue(symbol: "mmHg", dimension: Dimension(-1, 1, -2), scale: fixed(133322387415, -9))
        case "torr": UnitValue(symbol: "torr", dimension: Dimension(-1, 1, -2), scale: fixed(13332236842105263, -14))
        case "Hz", "hz", "hertz": UnitValue(symbol: "Hz", dimension: Dimension(0, 0, -1))
        case "A", "amp", "amps", "ampere", "amperes": UnitValue(symbol: "A", dimension: Dimension(0, 0, 0, 1))
        case "V", "volt", "volts": UnitValue(symbol: "V", dimension: Dimension(2, 1, -3, -1))
        case "Ω", "ohm", "ohms": UnitValue(symbol: "Ω", dimension: Dimension(2, 1, -3, -2))
        case "F", "farad", "farads": UnitValue(symbol: "F", dimension: Dimension(-2, -1, 4, 2))
        case "C", "coulomb", "coulombs": UnitValue(symbol: "C", dimension: Dimension(0, 0, 1, 1))
        case "H", "henry": UnitValue(symbol: "H", dimension: Dimension(2, 1, -2, -2))
        case "celsius": celsius
        case "fahrenheit": fahrenheit
        case "K", "kelvin": UnitValue(symbol: "K", dimension: .temperature)
        case "cd", "candela": UnitValue(symbol: "cd", dimension: Dimension(), luminous: 1)
        case "lm", "lumen": UnitValue(symbol: "lm", dimension: Dimension(), luminous: 1)
        case "lx", "lux": UnitValue(symbol: "lx", dimension: Dimension(-2), luminous: 1)
        case "sr", "steradian": UnitValue(symbol: "sr", dimension: .scalar)
        case "S", "siemens": UnitValue(symbol: "S", dimension: Dimension(-2, -1, 3, 2))
        case "Wb", "wb", "weber": UnitValue(symbol: "Wb", dimension: Dimension(2, 1, -2, -1))
        case "T", "tesla": UnitValue(symbol: "T", dimension: Dimension(0, 1, -2, -1))
        case "Bq", "bq", "becquerel": UnitValue(symbol: "Bq", dimension: Dimension(0, 0, -1))
        case "Gy", "gy", "gray": UnitValue(symbol: "Gy", dimension: Dimension(2, 0, -2))
        case "Sv", "sv", "sievert": UnitValue(symbol: "Sv", dimension: Dimension(2, 0, -2))
        case "kat", "katal": UnitValue(symbol: "kat", dimension: Dimension(0, 0, -1, 0, 0, 1))
        case "mol", "mole", "moles": UnitValue(symbol: "mol", dimension: Dimension(0, 0, 0, 0, 0, 1))
        case "rad", "radian", "radians": UnitValue(symbol: "rad", dimension: Dimension(0))
        case "°", "deg", "degree", "degrees": UnitValue(symbol: "°", dimension: Dimension(0), scale: fixed(1745329251994329577, -20))
        case "grad": UnitValue(symbol: "grad", dimension: Dimension(0), scale: fixed(1570796326794896619, -20))
        case "turn", "turns": UnitValue(symbol: "turn", dimension: Dimension(0), scale: fixed(6283185307179586477, -18))
        default: nil
        }
    }
    private static let prefixes: [(String, Int)] = [
        ("Q", 30), ("R", 27), ("r", -27), ("q", -30), ("da", 1), ("Y", 24), ("Z", 21), ("E", 18), ("P", 15), ("T", 12), ("G", 9), ("M", 6),
        ("k", 3), ("h", 2), ("d", -1), ("c", -2), ("m", -3), ("u", -6), ("µ", -6),
        ("μ", -6), ("n", -9), ("p", -12), ("f", -15), ("a", -18), ("z", -21), ("y", -24)
    ]
    private static let prefixable: Set<String> = ["m","g","s","L","bit","B","bps","J","cal","Wh","eV","W","N",
                                           "Pa","bar","Hz","A","V","Ω","F","C","H","mol","rad","K","cd","lm","lx","sr",
                                           "S","Wb","T","Bq","Gy","Sv","kat"]
    private static let binaryExponents: [Character: Int] = ["K": 1, "M": 2, "G": 3, "T": 4, "P": 5]

    private static let spelledPrefixes = [
        ("kilo", "k"), ("mega", "M"), ("giga", "G"), ("tera", "T"), ("peta", "P"),
        ("milli", "m"), ("centi", "c"), ("deci", "d"), ("micro", "µ"), ("nano", "n"), ("pico", "p"),
        ("kibi", "Ki"), ("mebi", "Mi"), ("gibi", "Gi"), ("tebi", "Ti")
    ]

    static func unit(_ raw: Substring, preferred: Dimension? = nil) -> UnitValue? {
        if preferred == Dimension(3), raw == "pt" { return base("pint") }
        switch raw {
        case "°C", "°c", "c", "celsius": return celsius
        case "°F", "°f", "f", "fahrenheit": return fahrenheit
        case "C" where preferred == .temperature: return celsius
        case "F" where preferred == .temperature: return fahrenheit
        case "K", "k", "kelvin": return UnitValue(symbol: "K", dimension: .temperature)
        default: break
        }
        let name: Substring
        switch raw {
        case "KG","Kg": name = "kg"
        case "KM","Km": name = "km"
        case "kb","KB": name = "kB"
        case "mb": name = "MB"
        case "gb": name = "GB"
        case "tb": name = "TB"
        case "pb": name = "PB"
        case "mbps","MBPS": name = "Mbps"
        case "gbps","GBPS": name = "Gbps"
        case "KBPS": name = "kbps"
        default: name = raw
        }
        if let value = base(name) { return value }
        if let value = prefixed(name) { return value }
        guard name.count > 1 else { return nil }
        let folded = name.lowercased()[...]
        if folded == "pt", preferred == Dimension(3) { return base("pint") }
        if let value = base(folded) { return value }
        for (word, symbol) in spelledPrefixes where folded.hasPrefix(word) {
            let rest = folded.dropFirst(word.count)
            guard rest.count > 1, let unit = base(rest), prefixable.contains(unit.symbol) else { continue }
            return prefixed((symbol + unit.symbol)[...])
        }
        return nil
    }

    private static func prefixed(_ name: Substring) -> UnitValue? {
        if name.count > 2, name.dropFirst().first == "i",
           let initial = name.first, let power = binaryExponents[initial],
           let base = base(name.dropFirst(2)), prefixable.contains(base.symbol) {
            return UnitValue(symbol: String(name.prefix(2)) + base.symbol, dimension: base.dimension,
                             scale: Decimal(Int64(1) << (power * 10)) * base.scale, luminous: base.luminous)
        }
        for (prefix, exponent) in prefixes where name.hasPrefix(prefix) || (prefix == "k" && name.hasPrefix("K")) {
            let rest = name.dropFirst(prefix.count)
            let unit = base(rest) ?? (rest.count > 1 ? base(rest.lowercased()[...]) : nil)
            guard let base = unit, prefixable.contains(base.symbol) else { continue }
            let scale = Decimal(sign: .plus, exponent: exponent, significand: base.scale)
            return UnitValue(symbol: prefix + base.symbol, dimension: base.dimension, scale: scale, luminous: base.luminous)
        }
        return nil
    }
    static let celsius = UnitValue(symbol: "°C", dimension: .temperature, offset: 273.15)
    static let fahrenheit = UnitValue(symbol: "°F", dimension: .temperature, scale: 5 / Decimal(9), offset: 459.67)
}
