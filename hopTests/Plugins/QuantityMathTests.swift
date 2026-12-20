import Foundation
import Testing
@testable import hop

struct QuantityMathTests {
    static let posix = Locale(identifier: "en_US_POSIX")
    static let known: Set<String> = ["EUR", "USD", "GBP", "BRL", "CHF"]
    static let rates: [String: Double] = ["EUR": 1, "USD": 1.25, "GBP": 0.8, "BRL": 5, "CHF": 1]

    /// "11.99 €", "5.3 km", "12:00", "+1 day", "8:15 span".
    static func run(_ input: String, rates: [String: Double]? = rates) throws -> String? {
        guard let r = try QuantityMath.evaluate(input, known: known, rates: rates) else { return nil }
        let q = r.quantity
        let n = Calculator.format(q.value, locale: posix)
        switch q.kind {
        case .scalar: return n
        case .unit(let u): return "\(n) \(u.symbol)"
        case .currency(_, let marker): return "\(n) \(marker)"
        case .clock:
            let (text, day) = QuantityMath.clock(q.value)
            return day == 0 ? text : "\(text) \(day > 0 ? "+" : "")\(day)d"
        case .span: return QuantityMath.span(q.value).copy + " span"
        }
    }

    @Test(arguments: [
        // Money
        ("23,98 €/ 2", "11.99 €"), ("€23,98 / 2", "11.99 €"), ("1.250,50 € / 2", "625.25 €"), ("$1,250.50 * 2", "2501 $"),
        ("100 € : 4", "25 €"), ("10 € + 5", "15 €"), ("80 € - 20%", "64 €"), ("100 eur * 3", "300 EUR"),
        ("$(2 + 3) * 2", "10 $"), ("r$10 * 2", "20 R$"), ("10 chf + 5 chf", "15 CHF"),
        // Other currencies and targets
        ("10 € + 5 $", "14 €"), ("23,98 € / 2 in usd", "14.9875 USD"), ("10 € + 5 $ v usd", "17.5 USD"),
        ("100 € / 50 €", "2"), ("20 € * 2 = $", "50 $"),
        // Percent of
        ("15% of 80 €", "12 €"), ("15 % od 80", "12"), ("20% of 50 km", "10 km"), ("10% of 200 + 5", "25"),
        // Units
        ("5 km / 2", "2.5 km"), ("5 km + 300 m", "5.3 km"), ("5 km + 300 m in m", "5300 m"), ("(2 + 3) kg * 4", "20 kg"),
        ("1,5 h - 30 min", "1 h"), ("20 °C + 5 °C", "25 °C"), ("100 km/h * 2", "200 km/h"), ("5 km + 3", "8 km"),
        ("2 m2 * 3", "6 m²"), ("5 in + 3 in", "8 in"), ("12 in * 2 in cm", "60.96 cm"), ("10 km / 2 km", "5"),
        ("2 fl oz * 3", "6 fl oz"),
        // Compound units
        ("1h 30min * 3", "4.5 h"), ("1 h 30 min * 3 v min", "270 min"), ("5 ft 11 in * 2", "11.8333333333 ft"),
        // Derived units
        ("120 km / 1,5 h", "80 km/h"), ("100 km / 80 km/h", "1.25 h"), ("80 km/h * 2 h", "160 km"),
        ("2 h * 80 km/h", "160 km"), ("4 GB / 100 Mbit/s", "320 s"), ("100 Mbit/s * 10 s", "1000 Mbit"),
        ("4 GB / 40 s", "0.1 GB/s"), ("4 GB / 40 s in MB/s", "100 MB/s"), ("10 mi / 2 h", "5 mph"),
        // Clock times
        ("9:15 + 2h 45min", "12:00"), ("23:30 + 45 min", "00:15 +1d"), ("17:30 - 9:15", "8:15 span"),
        ("9:15 pm + 30 min", "21:45"), ("12:00 - 90 min", "10:30"), ("1 h + 9:00", "10:00"), ("0:30 - 1 h", "23:30 -1d"),
        ("17:30 - 9:15 in min", "495 min"), ("9:00:30 + 30 s", "09:01"),
    ])
    func evaluates(_ input: String, _ expected: String) throws {
        #expect(try Self.run(input) == expected)
    }

    @Test(arguments: [
        "2 + 2", "safari", "5 km", "dinner 2 + 2", "9:15", "12 in in cm", "", "€", "15%", "1.250,50 + 1", "visual studio code",
    ])
    func notQuantityArithmetic(_ input: String) throws {
        #expect(try Self.run(input) == nil)
    }

    @Test(arguments: [
        "2 km * 3 km", "10 km / 2 kg", "20 °C + 50 °F", "10 € + 5 km", "9:15 + 9:15", "5 km + 300 m in usd", "10 € in km",
        "5 km / 0", "9:15 * 2", "5 km +", "(5 km", "10 € + 5 $ in xyz",
    ])
    func rejects(_ input: String) {
        #expect((try? Self.run(input)) == nil)
    }

    @Test func missingRates() throws {
        #expect(throws: QuantityMath.MathError.needsRates) { try Self.run("10 € + 5 $", rates: nil) }
        #expect(throws: QuantityMath.MathError.needsRates) { try Self.run("10 € * 2 in gbp", rates: ["EUR": 1]) }
        #expect(try Self.run("10 € * 2", rates: nil) == "20 €")
    }

    @Test func usesRatesOnlyWhenConverting() throws {
        #expect(try QuantityMath.evaluate("10 € * 2", known: Self.known, rates: Self.rates)?.usedRates == false)
        #expect(try QuantityMath.evaluate("10 € + 2 $", known: Self.known, rates: Self.rates)?.usedRates == true)
    }

    @Test func spans() {
        #expect(QuantityMath.span(9900) == ("2 h 45 min", "2:45"))
        #expect(QuantityMath.span(-1800) == ("−30 min", "−0:30"))
        #expect(QuantityMath.span(45) == ("45 s", "0:00:45"))
    }
}
