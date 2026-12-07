@testable import AshCalc
import Foundation
import Testing

private let rates = """
<Cube time="2026-11-06"><Cube currency="USD" rate="1.10"/><Cube currency="GBP" rate="0.85"/>
<Cube currency="JPY" rate="160.0"/><Cube currency="CAD" rate="1.50"/></Cube>
"""
private let us = Locale(identifier: "en_US")

@Suite struct CalculatorCorpus {
    @Test(arguments: [
        ("100 usd in eur", "€90.91"),
        ("1 mile in km", "1.60934 km"),
        ("1234567.891 usd to usd", "$1,234,567.89"),
        ("32f to c", "0 °C"),
        ("212 f to c", "100 °C"),
        ("1 l to ml", "1000 mL"),
        ("200 + 15%", "230"),
        ("100 - 20%", "80"),
        ("1 gb in mb", "1000 MB"),
        ("100 mbps to MB/s", "12.5 MB/s"),
        ("10 KG to lbs", "22.0462 lb"),
        ("$110 to eur", "€100.00"),
        ("1 year in seconds", "31,556,925 s"),
        ("1 mile in mm", "1,609,344 mm"),
        ("3 m^2 to cm^2", "30,000 cm^2"),
        ("10 m^2 to sqft", "107.639 sqft"),
        ("100 cm^2 to m^2", "0.01 m^2"),
        ("2 m^2 + 1 m^2", "3 m^2"),
        ("5 m^2 * 2", "10 m^2"),
        ("(10 m)^2 to m^2", "100 m^2"),
        ("2^3 m to cm", "800 cm"),
        ("10^3 m to km", "1 km"),
        ("9.8 m/s^2 to ft/s^2", "32.1522 ft/s^2"),
        ("2 s^-1 to ms^-1", "0.002 ms^-1"),
        ("1 m^3 to cm^3", "1,000,000 cm^3"),
        ("5 kilometers to miles", "3.10686 mi"),
        ("5 kilocalories to kJ", "20.92 kJ"),
        ("5 kcal to kJ", "20.92 kJ"),
        ("3 tablespoons to tsp", "9 tsp"),
        ("2 Teaspoons to ml", "9.85784 mL"),
        ("1/2 cup to ml", "118.294 mL"),
        ("1/2 cup", "0.5 cup"),
        ("-1/2 cup", "-0.5 cup"),
        ("10 / 2 / 4 cup", "1.25 cup"),
        ("1 / 2 / 2 cup", "0.25 cup"),
        ("(1+1)/2 cup to ml", "236.588 mL"),
        ("100 km / 2 h", "50 km/h"),
        ("3/4 cup + 1/2 cup to cups", "1.25 cup"),
        ("2 * 1/2 cup to ml", "236.588 mL"),
        ("1/2 in to cm", "1.27 cm"),
        ("10/2 km to mi", "3.10686 mi"),
        ("1/2 h to min", "30 min"),
        ("60 km / 2 h to km/h", "30 km/h"),
        ("2 hrs to mins", "120 min"),
        ("90 secs to min", "1.5 min"),
        ("10 stones to kg", "63.5029 kg"),
        ("3 carats to g", "0.6 g"),
        ("1 horsepower to W", "745.7 W"),
        ("2 yrs to wks", "104.355 wk"),
        ("sin(pi)", "0"),
        ("cos(pi/2)", "0"),
        ("tan(pi)", "0"),
        ("sin(180 deg)", "0"),
        ("sin(pi/6)", "0.5"),
        ("sin(0)", "0"),
        ("70 kilograms to pounds", "154.324 lb"),
        ("2 gigabytes to megabytes", "2000 MB"),
        ("5 centimeters to inches", "1.9685 in"),
        ("60 MPH to km/h", "96.5606 km/h"),
        ("100 Miles to km", "160.934 km"),
        ("1 kwh to J", "3,600,000 J"),
        ("1 KWH to J", "3,600,000 J"),
        ("1000 milliseconds to seconds", "1 s"),
        ("3 Gibibytes to Mebibytes", "3072 MiB"),
        ("5 Kilometres to metres", "5000 m"),
        ("1 microamperes to nanoamperes", "1000 nA"),
        ("1 Ms to ms", "1,000,000,000 ms"),
        ("1 B to b", "8 bit"),
        ("32 Fahrenheit to Celsius", "0 °C"),
        ("0 Celsius to Kelvin", "273.15 K"),
        ("1e100 °C to °F", "1.8e+100 °F"),
        ("123456789012345678 + 1", "123,456,789,012,345,679"),
        ("1e20 + 0", "100,000,000,000,000,000,000"),
        ("20!", "2,432,902,008,176,640,000"),
        ("0,500 * 2", "1"),
        ("5000-10-20", "4970"),
        ("1e12/7", "142,857,142,857"),
        ("123456789.12 usd to eur", "€112,233,444.65"),
        ("0.1 + 0.2", "0.3"),
        ("10 usd to aed", "AED\u{A0}36.73"),
        ("20% of 50", "10"),
        ("1,000 * 3", "3000"),
        ("2 x 3", "6"),
        ("72f to c", "22.2222 °C"),
        ("72 °F in celsius", "22.2222 °C"),
        ("1/3", "0.3333333333"),
        ("5 km in miles", "3.10686 mi"),
        ("100 c to f", "212 °F"),
        ("1000000 jpy to eur", "€6,250.00"),
        ("1 eur to jpy", "¥160"),
        ("8*9", "72"),
        ("8 * 9", "72"),
        ("8 *9", "72"),
        ("8×9", "72"),
        ("8 × 9", "72"),
        ("8 x 9", "72"),
        ("8x9", "72"),
        ("8X9", "72"),
        ("8 X 9", "72"),
        ("8x 9", "72"),
        ("8 x9", "72"),
        ("2.5x4", "10"),
        ("8·9", "72"),
        ("8⋅9", "72"),
        ("8∗9", "72"),
        ("8＊9", "72"),
        ("8−9", "-1"),
        ("8*9=", "72"),
        ("8*9 =", "72"),
        ("2(3+4)", "14"),
        ("(8)(9)", "72"),
        ("(2+3)(4)", "20"),
        ("sqrt(16)(2)", "8"),
        ("log10(100)", "2"),
        ("1 000 * 3", "3000"),
        ("10 000 + 5", "10,005"),
        ("8 * 9 + 1 000", "1072"),
        ("1 000 000 / 4", "250,000"),
        ("1 000.5 * 2", "2001"),
        ("10 % 3", "1"),
        ("10%3", "1"),
        ("2 + 10 % 4", "4"),
        ("7.5 % 2", "1.5"),
        ("(10 % 3) * 2", "2"),
        ("100 - 10 % 3", "99"),
        ("10 % 3 + 1", "2"),
        ("10 % .3", "0.1"),
        ("10. % 3", "1"),
        ("10 % 0.3", "0.1"),
        ("15% * 200", "30"),
        ("50%", "0.5"),
        ("0x10 + 0", "16"),
        ("0x10 * 2", "32"),
        ("10x10", "100"),
        ("1920x1080", "2,073,600"),
        ("mod(10, 3)", "1"),
        ("2 + 2", "4"),
        ("7/2", "3.5"),
        ("5 km to m", "5000 m"),
        ("110 USD to EUR", "€100.00"),
        ("100 eur -> usd", "$110.00"),
        ("3*10%4", "2"),
        ("2^10 % 3", "1"),
        ("-10 % 3", "-1"),
        ("10 % 2^3", "2"),
        ("10 / 4 % 3", "2.5"),
        ("10 % 3!", "4"),
        ("(1,000+2,000)*3", "9000"),
        ("12,5 * 2", "25"),
        ("1.000,50 € to usd", "$1,100.55"),
        ("5'11\" in cm", "180.34 cm"),
        ("6ft 2in to cm", "187.96 cm"),
        ("50k usd to eur", "€45,454.55"),
        ("2.5M / 12", "208,333.3333"),
        ("255 to hex", "0xff"),
        ("0xff to dec", "255"),
        ("42 in bin", "0b101010"),
        ("0b1010 + 0o77", "73"),
        ("2^3^2", "512"),
        ("1 KiB to bit", "8192 bit"),
        ("1 kWh to J", "3,600,000 J"),
        ("90 deg to rad", "1.5708 rad"),
        ("hypot3(2,3,6)", "7"),
        ("sin(90 deg)", "1"),
        ("212 F to C", "100 °C"),
        ("1 C to mC", "1000 mC"),
        ("1 mF to F", "0.001 F"),
        ("3 pt to inch", "0.0416667 in"),
        ("2 pt to qt", "1 qt"),
        ("1 Zm to Ym", "0.001 Ym"),
        ("1 MW to kW", "1000 kW"),
        ("1 TiB to GiB", "1024 GiB"),
        ("100 km/h to m/s", "27.7778 m/s"),
        ("1 A * 1 V to W", "1 W"),
        ("1 N / 1 m2 to Pa", "1 Pa"),
        ("1 atm to torr", "760 torr"),
        ("2 kg * 3 m / (1 s)^2 to N", "6 N"),
        ("1 Wb / 1 m2 to T", "1 T"),
        ("1 lm / 1 m2 to lx", "1 lx"),
        ("1 min to ms", "60,000 ms"),
        ("1.005 usd to usd", "$1.01"),
        ("1 usd to bhd", "BHD\u{A0}0.376"),
        ("1 usd to omr", "OMR\u{A0}0.385"),
        ("3! + 0!", "7"),
        ("cbrt(27) + sqr(4)", "19"),
        ("abs(-3) + trunc(2.9)", "5"),
        ("ceil(2.1) - floor(2.9)", "1"),
        ("round(1.9) + fract(2.5)", "2.5"),
        ("gamma(5) + factorial(3)", "30"),
        ("ln(exp(2)) + log2(8)", "5"),
        ("hypot2(3,4)", "5"),
        ("atan2(0,1) + asin(0) + acos(1) + atan(0)", "0"),
        ("sinh(0) + cosh(0) + tanh(0)", "1"),
        ("asinh(0) + acosh(1) + atanh(0)", "0"),
        ("cos(0) + tan(0) + log(10)", "2"),
        ("2 pi", "6.283185307"),
        ("1e-3 + 0", "0.001"),
        ("10 % sqrt(9)", "1"),
        ("10 % -3", "1"),
        ("0xffffffffffffffff to dec", "18446744073709551615"),
        ("-255 to hex", "-0xff"),
    ])
    func result(input: String, expected: String) {
        #expect(Calculator(ratesXML: rates, locale: us)?.evaluate(input) == expected)
    }

    /// Money as the region writes it. An amount alone is converted to the
    /// region's currency, and $ or a dollar is the region's own where it
    /// writes its money with $.
    @Test(arguments: [
        ("€50", "en_US", "$55.00"),
        ("50 €", "en_US", "$55.00"),
        ("£85", "en_US", "$110.00"),
        ("100 yen", "en_US", "$0.69"),
        ("100 dollars to euros", "en_US", "€90.91"),
        ("1 euro to dollars", "en_US", "$1.10"),
        ("-5 usd to eur", "en_US", "-€4.55"),
        ("$100 + $20", "en_US", "$120.00"),
        ("20 pounds to kg", "en_US", "9.07185 kg"),
        ("100 usd to eur", "de_DE", "90,91\u{A0}€"),
        ("$100", "de_DE", "90,91\u{A0}€"),
        ("1234567.891 usd to usd", "de_DE", "1.234.567,89\u{A0}$"),
        ("100 usd", "en_GB", "£77.27"),
        ("1 euro to dollars", "en_GB", "US$1.10"),
        ("$100", "ja_JP", "¥14,545"),
        ("$150 to eur", "en_CA", "€100.00"),
        ("150 dollars to eur", "en_CA", "€100.00"),
        ("100 usd", "en_CA", "$136.36"),
        ("1 eur to usd", "en_CA", "US$1.10"),
    ])
    func money(input: String, locale: String, expected: String) {
        #expect(Calculator(ratesXML: rates, locale: Locale(identifier: locale))?.evaluate(input) == expected)
    }

    /// Already in the region's currency, or a region with no rate: nothing to convert.
    @Test(arguments: [("$100", "en_US"), ("100 usd", "en_US"), ("€50", "de_DE"), ("100 yen", "ja_JP"), ("$100", "en_CA"), ("100 usd", "ar_EG")])
    func amountAlone(input: String, locale: String) {
        #expect(Calculator(ratesXML: rates, locale: Locale(identifier: locale))?.evaluate(input) == nil)
    }

    @Test(arguments: [
        "1 m^2.5 to cm^2",
        "0 500 * 2",
        "8x",
        "x9",
        "8x ",
        "3d",
        "5 km",
        "5 m/s^2",
        "tan(pi/2)",
        "iPhone 15",
        "iphone 15 pro",
        "12:30",
        "2024-01-01",
        "2+2=4",
        "1==1",
        "1 2",
        "1 2 + 3",
        "1 0000 + 1",
        "12 34",
        "1.5 000",
        "1 000",
        "safari",
        "1Password",
        "let x = 3",
        "8 * 9 ==",
        "4x4 truck",
        "box 9",
        "=",
        "%",
        "1e3 2",
        "10 % 3 km",
        "3*+10%4",
        "-+10 % 3",
        "+10 % 3",
        "",
        "42",
        "2 +",
        "fn f(x) = 1",
        "x = 4",
        "sum(range(1, 1e9))",
        "now() + 1 day",
        "1000000!",
        "1c",
        "1 kg to km",
        "5 m/s",
        "7 MB/s",
        "(1 m)^128",
        "exp(1000)",
        "sqrt(-1)",
        "171!",
        "(-1)!",
        "3.3!",
        "gcd(1, NaN)",
        "gcd(1, ln(-1))",
        "lcm(1, exp(1000))",
        "gcd(1, 0/0)",
        "fibonacci(1e9)",
        "lucas(1e7)",
        "1e9 // fibonacci",
        "5 -> fibonacci",
        "root_newton(sin, cos, 1, 1e-300)",
        "range(1, 1e9) // sum",
        "1e300!",
        "1e15!",
        "1e308!!!!!!!!!!",
        "factorial(1e15)",
        "10^10^10^10",
        "catalan(1e9)",
        "binom(1e9, 5e8)",
        "gcd(1, 10^400)",
        "gcd(1, sqrt(-1))",
        "lcm(2, 1e308*10)",
        "_poisson(-1,1)",
        "_linspace_helper(0,1,1e9,0)",
        "\"{(1):>999999999}\"",
        "\"{(1):.99999999}\"",
    ])
    func refused(input: String) { #expect(Calculator(ratesXML: nil)?.evaluate(input) == nil) }

    @Test func offlineAndMissingRates() {
        #expect(Calculator(ratesXML: nil)?.evaluate("10 usd to eur") == nil)
        #expect(Calculator(ratesXML: nil, useFallbackRates: true)?.evaluate("10 usd to eur") != nil)
    }

    @Test func repeatedEvaluation() {
        let calc = Calculator(ratesXML: rates)
        for _ in 0..<1000 { #expect(calc?.evaluate("12.5 kg to lb") == "27.5578 lb") }
    }

    @Test func dimensionFitsInOneWord() { #expect(MemoryLayout<AshCalc.Dimension>.size == 8) }

    @Test func boundedInput() {
        let calc = Calculator(ratesXML: nil)
        #expect(calc?.evaluate(String(repeating: "(", count: 120) + "1" + String(repeating: ")", count: 120)) == nil)
        #expect(calc?.evaluate(String(repeating: "9", count: 257)) == nil)
        for n in 28...36 {
            let nested = String(repeating: "sin(", count: n) + "0" + String(repeating: ")", count: n)
            #expect(calc?.evaluate(nested) == (n < 32 ? "0" : nil))
        }
        var seed: UInt64 = 47
        let chars = Array("0123456789+-%^!().e/*x$KM to in ½°≈")
        let elapsed = ContinuousClock().measure {
            for _ in 0..<5000 {
                seed = seed &* 6364136223846793005 &+ 1
                let size = Int(seed >> 32) % 270
                var input = ""
                for _ in 0..<size {
                    seed = seed &* 6364136223846793005 &+ 1
                    input.append(chars[Int(seed >> 32) % chars.count])
                }
                _ = calc?.evaluate(input)
            }
        }
        #expect(elapsed < .seconds(10))
    }

    @Test func calendarQueries() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        #expect(DateTimeEvaluator.evaluate("unix 1700000000") == "2023-11-14 22:13 UTC")
        #expect(DateTimeEvaluator.evaluate("today + 90 days", now: now, localZone: .gmt) == "2024-02-12")
        #expect(DateTimeEvaluator.evaluate("days until dec 25", now: now, localZone: .gmt) == "41 days")
        #expect(DateTimeEvaluator.evaluate("3pm new york in london", now: now)?.hasPrefix("20:00") == true)
        // At 01:00 UTC on March 11 it is still March 10 in New York.
        // The spring-forward gap moves 02:30 to 03:30 EDT that same day.
        let afterSpringForward = Date(timeIntervalSince1970: 1_710_118_800)
        #expect(DateTimeEvaluator.evaluate("2:30am new york in utc", now: afterSpringForward, localZone: .gmt)?.hasPrefix("07:30") == true)
        #expect(DateTimeEvaluator.evaluate("3pm EST in CET", now: now)?.hasPrefix("21:00") == true)
        #expect(DateTimeEvaluator.evaluate("now in Tokyo", now: now)?.hasPrefix("07:13") == true)
        #expect(DateTimeEvaluator.evaluate("time in Lisbon", now: now)?.hasPrefix("22:13") == true)
    }
}
