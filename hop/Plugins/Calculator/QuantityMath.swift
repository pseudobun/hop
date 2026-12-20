import Foundation

/// Arithmetic on quantities: money ("23,98 €/ 2", "10 € + 5 $"), units ("5 km + 300 m",
/// "1h 30min * 3", "120 km / 1,5 h"), clock times ("9:15 + 2h 45min") and "15% of 80 €",
/// optionally converted at the end ("… in usd", "… to mi", "… v min"). Plain numbers stay
/// with `Calculator`.
///
/// Sums take the first operand's unit or currency; a bare number in a sum takes it too
/// ("5 km + 3" is 8 km). Units of one kind convert into each other; distance or data over time
/// gives a speed or a rate, and back. Other currencies convert at the exchange rates.
nonisolated enum QuantityMath {
    enum MathError: Error, Equatable { case syntax, mismatch, divisionByZero, domain, needsRates }

    enum Kind {
        case scalar
        case unit(Converter.UnitInfo)
        /// `marker`: how to write it after an amount, the symbol typed ("€") or the code.
        case currency(code: String, marker: String)
        /// Seconds since midnight; may run past a day either way.
        case clock
        /// Seconds between two clock times.
        case span

        var isScalar: Bool { if case .scalar = self { true } else { false } }
    }

    struct Quantity {
        var value: Decimal
        var kind: Kind = .scalar
        var isPercent = false

        /// A percentage as the fraction it is.
        var resolved: Quantity { isPercent ? Quantity(value: value / 100) : self }
    }

    struct Result {
        let quantity: Quantity
        /// A currency was converted, so the rates were read.
        let usedRates: Bool
    }

    /// nil when the input isn't quantity arithmetic: no unit, money, clock time or "of", or no
    /// operator. Throws when it is but can't be worked out; `needsRates` when a rate is missing.
    static func evaluate(_ input: String, known: Set<String>, rates: [String: Double]?) throws -> Result? {
        guard let (tokens, target) = try? tokenize(input, known: known),
              tokens.contains(where: \.isQuantity), tokens.contains(where: \.isOperator) else { return nil }
        let context = Context(rates: rates)
        var parser = Parser(tokens: tokens, context: context)
        var q = try parser.expression(0)
        guard parser.isAtEnd else { throw MathError.syntax }
        q = q.resolved
        if let target { q = try convert(q, to: target, known: known, context) }
        return Result(quantity: q, usedRates: context.usedRates)
    }

    final class Context {
        let rates: [String: Double]?
        var usedRates = false
        init(rates: [String: Double]?) { self.rates = rates }

        func exchange(_ amount: Decimal, from: String, to: String) throws -> Decimal {
            guard from != to else { return amount }
            usedRates = true
            guard let rates, let v = ExchangeRates.convert(amount, from: from, to: to, rates: rates) else { throw MathError.needsRates }
            return v
        }
    }

    // MARK: - Tokens

    enum Token {
        case number(Decimal)
        case clock(Decimal)
        case unit(Converter.UnitInfo)
        case currency(String, String)
        case op(Character)
        case of
        case function(String)
        case lparen, rparen

        var isQuantity: Bool {
            switch self {
            case .unit, .currency, .clock, .of: true
            default: false
            }
        }

        var isOperator: Bool {
            switch self {
            case .op(let c): c != "%"
            case .of: true
            default: false
            }
        }
    }

    static let currencySymbols: Set<Character> = ["$", "€", "£", "¥", "₹", "₩", "₽", "₺", "₴", "₪", "฿", "₫", "₱"]
    private static let separatorWords: Set<String> = ["to", "in", "into", "as", "v", "na"]
    private static let separatorSymbols = ["=>", "->", "→", "="]
    /// Letter currency markers that are not units ("ft" stays feet).
    private static let letterCurrencies = ["zł": "PLN", "kč": "CZK", "chf": "CHF"]
    private static let pi = Decimal(string: "3.14159265358979323846264338327950288")!
    private static let e = Decimal(string: "2.71828182845904523536028747135266250")!

    private static func isWordChar(_ c: Character) -> Bool { c.isLetter || "°µ²³".contains(c) }

    /// The tokens, and the target after a separator ("in usd", "to mi", "= km") if there is one.
    static func tokenize(_ input: String, known: Set<String>) throws -> ([Token], String?) {
        var trimmed = input.trimmingCharacters(in: .whitespaces)
        while trimmed.hasSuffix("?") { trimmed.removeLast() }
        let chars = Array(trimmed)
        guard !chars.isEmpty, chars.count < 160 else { throw MathError.syntax }
        var tokens: [Token] = []
        var i = 0
        func rest(_ from: Int) -> String { from < chars.count ? String(chars[from...]).trimmingCharacters(in: .whitespaces) : "" }

        while i < chars.count {
            let c = chars[i]
            if c.isWhitespace { i += 1; continue }
            if let s = separatorSymbols.first(where: { matches(chars, at: i, $0) }) {
                let target = rest(i + s.count)
                guard !tokens.isEmpty, !target.isEmpty else { throw MathError.syntax }
                return (tokens, target)
            }
            if Calculator.startsNumber(chars, at: i) {
                if let (seconds, end) = scanClock(chars, at: i) {
                    tokens.append(.clock(seconds))
                    i = end
                } else {
                    let (value, end) = try Calculator.scanNumber(chars, at: i)
                    tokens.append(.number(value))
                    i = end
                }
                continue
            }
            if currencySymbols.contains(c), let code = CurrencyParser.symbols[String(c)] {
                tokens.append(.currency(code, String(c)))
                i += 1
                continue
            }
            if isWordChar(c) {
                var j = i
                // "km/h", "MB/s": a slash between letters belongs to the unit.
                while j < chars.count, isWordChar(chars[j]) || (chars[j] == "/" && j > i && j + 1 < chars.count && chars[j + 1].isLetter) {
                    j += 1
                }
                let word = String(chars[i..<j]), lower = word.lowercased()
                // "r$", "us$", "c$"
                if j < chars.count, chars[j] == "$", let code = CurrencyParser.symbols[lower + "$"] {
                    tokens.append(.currency(code, word.uppercased() + "$"))
                    i = j + 1
                    continue
                }
                // "in" is also inches: a separator only before a unit or currency.
                if separatorWords.contains(lower), !tokens.isEmpty {
                    let target = rest(j)
                    if !target.isEmpty, lower != "in" || isTarget(target, known: known) { return (tokens, target) }
                }
                if lower == "of" || lower == "od" {
                    tokens.append(.of)
                } else if lower == "pi" || word == "π" {
                    tokens.append(.number(pi))
                } else if word == "e" {
                    tokens.append(.number(e))
                } else if Calculator.functionNames.contains(lower) {
                    tokens.append(.function(lower))
                } else if let (u, end) = twoWordUnit(chars, word: word, end: j) {
                    tokens.append(.unit(u))
                    i = end
                    continue
                } else if j < chars.count, chars[j] == "2" || chars[j] == "3",
                          j + 1 == chars.count || !(Calculator.isDigit(chars[j + 1]) || chars[j + 1] == "." || chars[j + 1] == ","),
                          let u = Converter.unit(word + String(chars[j])) {
                    // "m2", "km3"
                    tokens.append(.unit(u))
                    i = j + 1
                    continue
                } else if let u = Converter.unit(word) {
                    tokens.append(.unit(u))
                } else if let code = currencyWord(lower, known: known) {
                    tokens.append(.currency(code, code))
                } else {
                    throw MathError.syntax
                }
                i = j
                continue
            }
            switch c {
            case "+": tokens.append(.op("+"))
            case "-", "−", "–": tokens.append(.op("-"))
            case "*", "×", "·": tokens.append(.op("*"))
            case "/", "÷", ":": tokens.append(.op("/"))
            case "^": tokens.append(.op("^"))
            case "%": tokens.append(.op("%"))
            case "(": tokens.append(.lparen)
            case ")": tokens.append(.rparen)
            default: throw MathError.syntax
            }
            i += 1
        }
        return (tokens, nil)
    }

    private static func matches(_ chars: [Character], at i: Int, _ s: String) -> Bool {
        let p = Array(s)
        return i + p.count <= chars.count && Array(chars[i..<(i + p.count)]) == p
    }

    static func isTarget(_ s: String, known: Set<String>) -> Bool {
        Converter.unit(s) != nil || CurrencyParser.currency(s, known: known) != nil
    }

    static func currencyWord(_ lower: String, known: Set<String>) -> String? {
        if let c = CurrencyParser.names[lower] ?? letterCurrencies[lower] { return c }
        let upper = lower.uppercased()
        return upper.count == 3 && upper.allSatisfy(\.isLetter) && known.contains(upper) ? upper : nil
    }

    /// "fl oz", "long ton", "sq ft", "light year": the word and the next one as one unit.
    private static func twoWordUnit(_ chars: [Character], word: String, end: Int) -> (Converter.UnitInfo, Int)? {
        var k = end
        guard k < chars.count, chars[k] == " " else { return nil }
        while k < chars.count, chars[k] == " " { k += 1 }
        var m = k
        while m < chars.count, isWordChar(chars[m]) { m += 1 }
        guard m > k else { return nil }
        let next = String(chars[k..<m])
        guard !separatorWords.contains(next.lowercased()), let u = Converter.unit("\(word) \(next)") else { return nil }
        return (u, m)
    }

    /// "9:15", "09:15:30", "9:15 pm", "21:00": seconds since midnight.
    static func scanClock(_ chars: [Character], at start: Int) -> (Decimal, Int)? {
        func digits(_ from: Int) -> (Int, Int)? {
            var j = from, n = 0
            while j < chars.count, Calculator.isDigit(chars[j]) { n = n * 10 + Int(String(chars[j]))!; j += 1 }
            return j > from ? (n, j) : nil
        }
        guard let (h, a) = digits(start), a - start <= 2, a < chars.count, chars[a] == ":",
              let (m, b) = digits(a + 1), b - a - 1 == 2, m < 60 else { return nil }
        var end = b, seconds = 0
        if b < chars.count, chars[b] == ":" {
            guard let (s, c) = digits(b + 1), c - b - 1 == 2, s < 60 else { return nil }
            seconds = s
            end = c
        }
        guard end == chars.count || !(Calculator.isDigit(chars[end]) || chars[end] == "." || chars[end] == ",") else { return nil }
        var hour = h
        // "9:15 pm", "9:15am"
        var k = end
        while k < chars.count, chars[k] == " " { k += 1 }
        if k + 1 < chars.count, ["am", "pm"].contains(String(chars[k...(k + 1)]).lowercased()),
           k + 2 == chars.count || !chars[k + 2].isLetter {
            guard (1...12).contains(h) else { return nil }
            let pm = chars[k].lowercased() == "p"
            hour = h % 12 + (pm ? 12 : 0)
            end = k + 2
        }
        guard hour <= 24 else { return nil }
        return (Decimal(hour * 3600 + m * 60 + seconds), end)
    }

    // MARK: - Parser

    struct Parser {
        let tokens: [Token]
        let context: Context
        var pos = 0
        var isAtEnd: Bool { pos >= tokens.count }

        mutating func next() -> Token? {
            guard pos < tokens.count else { return nil }
            defer { pos += 1 }
            return tokens[pos]
        }

        func peek(_ ahead: Int = 0) -> Token? { pos + ahead < tokens.count ? tokens[pos + ahead] : nil }

        static func infixPower(_ op: Character) -> (left: Int, right: Int)? {
            switch op {
            case "+", "-": (10, 11)
            case "*", "/": (20, 21)
            case "^": (41, 40)
            default: nil
            }
        }

        mutating func expression(_ minPower: Int) throws -> Quantity {
            var lhs = try prefix()
            loop: while let token = peek() {
                switch token {
                case .op("%"):
                    guard 50 >= minPower else { break loop }
                    pos += 1
                    guard case .scalar = lhs.kind, !lhs.isPercent else { throw MathError.syntax }
                    lhs.isPercent = true
                case .of:
                    // "15% of 80 €", "15 % od 80"
                    guard 15 >= minPower else { break loop }
                    pos += 1
                    // "15% of 80", "(1/3) of 90", "0.5 of 100"; not "2 of 3"
                    guard lhs.isPercent || (lhs.kind.isScalar && lhs.value > 0 && lhs.value < 1) else { throw MathError.syntax }
                    let rhs = try expression(16)
                    lhs = try QuantityMath.multiply(lhs.resolved, rhs.resolved)
                case .op(let op):
                    guard let p = Self.infixPower(op), p.left >= minPower else { break loop }
                    pos += 1
                    let rhs = try expression(p.right)
                    lhs = try QuantityMath.binary(op, lhs, rhs, context)
                case .rparen:
                    break loop
                default:
                    throw MathError.syntax
                }
            }
            return lhs
        }

        mutating func prefix() throws -> Quantity {
            guard let token = next() else { throw MathError.syntax }
            switch token {
            case .number(let d):
                return try postfix(Quantity(value: d))
            case .clock(let s):
                return Quantity(value: s, kind: .clock)
            case .currency(let code, let marker):
                // "€23,98", "$(2 + 3)"
                let operand = try primary()
                guard case .scalar = operand.kind, !operand.isPercent else { throw MathError.syntax }
                return Quantity(value: operand.value, kind: .currency(code: code, marker: marker))
            case .op("-"):
                var q = try expression(30)
                if case .clock = q.kind { throw MathError.mismatch }
                q.value = -q.value
                return q
            case .op("+"):
                return try expression(30)
            case .lparen:
                let inner = try expression(0)
                guard case .rparen? = next() else { throw MathError.syntax }
                return try postfix(inner)
            case .function(let name):
                guard case .lparen? = next() else { throw MathError.syntax }
                let arg = try expression(0).resolved
                guard case .rparen? = next(), case .scalar = arg.kind else { throw MathError.syntax }
                do {
                    return try postfix(Quantity(value: try Calculator.Node.call(name, .number(arg.value)).eval()))
                } catch {
                    throw MathError.domain
                }
            default:
                throw MathError.syntax
            }
        }

        /// A number or a bracket, without what follows it.
        mutating func primary() throws -> Quantity {
            switch next() {
            case .number(let d)?: return Quantity(value: d)
            case .lparen?:
                let inner = try expression(0)
                guard case .rparen? = next() else { throw MathError.syntax }
                return inner
            default: throw MathError.syntax
            }
        }

        /// A unit or currency after a number or bracket: "5 km", "(2 + 3) kg", "23,98 €".
        mutating func postfix(_ q: Quantity) throws -> Quantity {
            guard case .scalar = q.kind, !q.isPercent else { return q }
            switch peek() {
            case .unit(let u)?:
                pos += 1
                var total = q.value
                // "1 h 30 min", "5 ft 11 in": parts of one kind add up in the first unit.
                while case .number(let n)? = peek(), case .unit(let v)? = peek(1), Converter.sameDimension(u.unit, v.unit) {
                    pos += 2
                    total += try QuantityMath.convertDifference(n, from: v, to: u)
                }
                return Quantity(value: total, kind: .unit(u))
            case .currency(let code, let marker)?:
                pos += 1
                return Quantity(value: q.value, kind: .currency(code: code, marker: marker))
            default:
                return q
            }
        }
    }

    // MARK: - Operations

    static func binary(_ op: Character, _ a: Quantity, _ b: Quantity, _ context: Context) throws -> Quantity {
        switch op {
        case "+", "-": return try add(a, b, subtract: op == "-", context)
        case "*": return try multiply(a.resolved, b.resolved)
        case "/": return try divide(a.resolved, b.resolved, context)
        case "^":
            let a = a.resolved, b = b.resolved
            guard case .scalar = a.kind, case .scalar = b.kind else { throw MathError.mismatch }
            do { return Quantity(value: try Calculator.power(a.value, b.value)) } catch { throw MathError.domain }
        default: throw MathError.syntax
        }
    }

    static func add(_ a: Quantity, _ b: Quantity, subtract: Bool, _ context: Context) throws -> Quantity {
        let sign: Decimal = subtract ? -1 : 1
        // "80 € - 20%", "5 km + 10%": a ± a·b/100
        if b.isPercent, !a.isPercent {
            var r = a
            r.value = a.value + sign * a.value * b.value / 100
            return r
        }
        let a = a.resolved, b = b.resolved
        switch (a.kind, b.kind) {
        case (.scalar, .scalar):
            return Quantity(value: a.value + sign * b.value)
        case (.clock, .clock):
            guard subtract else { throw MathError.mismatch }
            return Quantity(value: a.value - b.value, kind: .span)
        case (.clock, _):
            guard let s = seconds(b) else { throw MathError.mismatch }
            return Quantity(value: a.value + sign * s, kind: .clock)
        case (_, .clock):
            guard !subtract, let s = seconds(a) else { throw MathError.mismatch }
            return Quantity(value: b.value + s, kind: .clock)
        case (.span, _):
            guard let s = seconds(b) else { throw MathError.mismatch }
            return Quantity(value: a.value + sign * s, kind: .span)
        case (.unit(let u), .span):
            guard u.unit is UnitDuration, let secondsUnit = Converter.unit(symbol: "s") else { throw MathError.mismatch }
            return Quantity(value: a.value + sign * convert(b.value, from: secondsUnit, to: u), kind: a.kind)
        case (_, .span):
            throw MathError.mismatch
        case (.scalar, _):
            var r = b
            r.value = a.value + sign * b.value
            return r
        case (_, .scalar):
            var r = a
            r.value = a.value + sign * b.value
            return r
        case (.unit(let u), .unit(let v)):
            guard Converter.sameDimension(u.unit, v.unit) else { throw MathError.mismatch }
            return Quantity(value: a.value + sign * (try convertDifference(b.value, from: v, to: u)), kind: a.kind)
        case (.currency(let code, _), .currency(let other, _)):
            return Quantity(value: a.value + sign * (try context.exchange(b.value, from: other, to: code)), kind: a.kind)
        default:
            throw MathError.mismatch
        }
    }

    static func multiply(_ a: Quantity, _ b: Quantity) throws -> Quantity {
        switch (a.kind, b.kind) {
        case (.scalar, .scalar):
            return Quantity(value: a.value * b.value)
        case (.clock, _), (_, .clock):
            throw MathError.mismatch
        case (.scalar, _):
            var r = b
            r.value = a.value * b.value
            return r
        case (_, .scalar):
            var r = a
            r.value = a.value * b.value
            return r
        default:
            guard let r = rateTimesTime(a, b) ?? rateTimesTime(b, a) else { throw MathError.mismatch }
            return r
        }
    }

    static func divide(_ a: Quantity, _ b: Quantity, _ context: Context) throws -> Quantity {
        guard b.value != 0 else { throw MathError.divisionByZero }
        switch (a.kind, b.kind) {
        case (.clock, _), (_, .clock):
            throw MathError.mismatch
        case (_, .scalar):
            var r = a
            r.value = a.value / b.value
            return r
        case (.unit(let u), .unit(let v)) where Converter.sameDimension(u.unit, v.unit):
            return Quantity(value: a.value / (try convertDifference(b.value, from: v, to: u)))
        case (.currency(let code, _), .currency(let other, _)):
            return Quantity(value: a.value / (try context.exchange(b.value, from: other, to: code)))
        default:
            if let sa = seconds(a), let sb = seconds(b) {
                guard sb != 0 else { throw MathError.divisionByZero }
                return Quantity(value: sa / sb)
            }
            guard let r = try quotient(a, b) else { throw MathError.mismatch }
            return r
        }
    }

    // MARK: - Derived units

    /// Speed × time → distance, rate × time → data.
    private static func rateTimesTime(_ rate: Quantity, _ time: Quantity) -> Quantity? {
        guard case .unit(let r) = rate.kind, let s = seconds(time) else { return nil }
        let x = double(rate.value), t = double(s)
        if r.unit is UnitSpeed {
            let meters = base(x, r, UnitSpeed.metersPerSecond) * t
            return make(meters, base: UnitLength.meters, in: numerator(of: r, ["mph": "mi", "kn": "nmi"]) ?? "m")
        }
        if r.unit is UnitDataRate {
            let bits = base(x, r, UnitDataRate.bitsPerSecond) * t
            return make(bits, base: UnitInformationStorage.bits, in: numerator(of: r, [:]) ?? "B")
        }
        return nil
    }

    /// Distance or data over time → speed or rate; distance over speed or data over rate → time.
    private static func quotient(_ a: Quantity, _ b: Quantity) throws -> Quantity? {
        guard case .unit(let u) = a.kind else { return nil }
        let x = double(a.value)
        if let s = seconds(b) {
            let t = double(s)
            guard t != 0 else { throw MathError.divisionByZero }
            let timeSymbol: String = if case .unit(let v) = b.kind { v.symbol } else { "s" }
            if u.unit is UnitLength {
                let mps = base(x, u, UnitLength.meters) / t
                let candidates = ["\(u.symbol)/\(timeSymbol)", u.symbol == "mi" ? "mph" : "", u.symbol == "km" ? "km/h" : "", "m/s"]
                return make(mps, base: UnitSpeed.metersPerSecond, in: candidates.first { isSpeedOrRate($0, UnitSpeed.self) } ?? "m/s")
            }
            if u.unit is UnitInformationStorage {
                let bps = base(x, u, UnitInformationStorage.bits) / t
                return make(bps, base: UnitDataRate.bitsPerSecond, in: ["\(u.symbol)/s", "bit/s"].first { isSpeedOrRate($0, UnitDataRate.self) } ?? "bit/s")
            }
            return nil
        }
        guard case .unit(let r) = b.kind else { return nil }
        let y = double(b.value)
        if u.unit is UnitLength, r.unit is UnitSpeed {
            let v = base(y, r, UnitSpeed.metersPerSecond)
            guard v != 0 else { throw MathError.divisionByZero }
            return duration(base(x, u, UnitLength.meters) / v, like: r)
        }
        if u.unit is UnitInformationStorage, r.unit is UnitDataRate {
            let v = base(y, r, UnitDataRate.bitsPerSecond)
            guard v != 0 else { throw MathError.divisionByZero }
            return duration(base(x, u, UnitInformationStorage.bits) / v, like: r)
        }
        return nil
    }

    private static func isSpeedOrRate(_ symbol: String, _ type: Dimension.Type) -> Bool {
        guard !symbol.isEmpty, let u = Converter.unit(symbol: symbol) else { return false }
        return u.unit.isKind(of: type)
    }

    /// "km" of "km/h", "MB" of "MB/s", "mi" of "mph".
    private static func numerator(of rate: Converter.UnitInfo, _ special: [String: String]) -> String? {
        let symbol = special[rate.symbol] ?? String(rate.symbol.split(separator: "/").first ?? "")
        return Converter.unit(symbol: symbol) != nil ? symbol : nil
    }

    /// Seconds in the speed's own time unit ("h" of km/h), else in a readable one.
    private static func duration(_ seconds: Double, like rate: Converter.UnitInfo) -> Quantity? {
        let special = ["mph": "h", "kn": "h"]
        let denominator = special[rate.symbol] ?? (rate.symbol.split(separator: "/").count == 2 ? String(rate.symbol.split(separator: "/")[1]) : "")
        let symbol = Converter.unit(symbol: denominator).map { $0.unit is UnitDuration } == true
            ? denominator : abs(seconds) >= 7200 ? "h" : abs(seconds) >= 120 ? "min" : "s"
        return make(seconds, base: UnitDuration.seconds, in: symbol)
    }

    private static func make(_ value: Double, base: Dimension, in symbol: String) -> Quantity? {
        guard value.isFinite, let info = Converter.unit(symbol: symbol) else { return nil }
        let v = Measurement(value: value, unit: base).converted(to: info.unit).value
        guard v.isFinite else { return nil }
        return Quantity(value: Calculator.roundedDecimal(v), kind: .unit(info))
    }

    private static func base(_ value: Double, _ u: Converter.UnitInfo, _ to: Dimension) -> Double {
        Measurement(value: value, unit: u.unit).converted(to: to).value
    }

    // MARK: - Conversion

    static func double(_ d: Decimal) -> Double { NSDecimalNumber(decimal: d).doubleValue }

    /// Seconds in a duration or a span; nil for anything else.
    static func seconds(_ q: Quantity) -> Decimal? {
        switch q.kind {
        case .span: return q.value
        case .unit(let u) where u.unit is UnitDuration:
            return Calculator.roundedDecimal(base(double(q.value), u, UnitDuration.seconds))
        default: return nil
        }
    }

    static func convert(_ v: Decimal, from: Converter.UnitInfo, to: Converter.UnitInfo) -> Decimal {
        guard from.symbol != to.symbol else { return v }
        return Calculator.roundedDecimal(Measurement(value: double(v), unit: from.unit).converted(to: to.unit).value)
    }

    /// For sums and ratios: only units that scale (5 °C + 41 °F means nothing).
    static func convertDifference(_ v: Decimal, from: Converter.UnitInfo, to: Converter.UnitInfo) throws -> Decimal {
        guard from.symbol != to.symbol || from.name != to.name else { return v }
        guard let a = from.unit.converter as? UnitConverterLinear, a.constant == 0,
              let b = to.unit.converter as? UnitConverterLinear, b.constant == 0, b.coefficient != 0 else { throw MathError.mismatch }
        return convert(v, from: from, to: to)
    }

    /// "… in usd", "… to mi", "… v min".
    static func convert(_ q: Quantity, to target: String, known: Set<String>, _ context: Context) throws -> Quantity {
        switch q.kind {
        case .unit(let u):
            let exact = Converter.unit(target).flatMap { Converter.sameDimension($0.unit, u.unit) ? $0 : nil }
            guard let t = exact ?? Converter.completion(target, like: u) else { throw MathError.mismatch }
            return Quantity(value: convert(q.value, from: u, to: t), kind: .unit(t))
        case .span:
            guard let t = Converter.unit(target), t.unit is UnitDuration, let s = Converter.unit(symbol: "s") else { throw MathError.mismatch }
            return Quantity(value: convert(q.value, from: s, to: t), kind: .unit(t))
        case .currency(let code, _):
            guard let to = CurrencyParser.currency(target, known: known) else { throw MathError.mismatch }
            let marker = target.contains(where: { currencySymbols.contains($0) }) ? target : to
            return Quantity(value: try context.exchange(q.value, from: code, to: to), kind: .currency(code: to, marker: marker))
        default:
            throw MathError.mismatch
        }
    }

    // MARK: - Formatting

    /// "12:00", "07:05:30", and how many days it runs over.
    static func clock(_ seconds: Decimal) -> (text: String, dayShift: Int) {
        let total = NSDecimalNumber(decimal: seconds).intValue
        let day = Int((Double(total) / 86_400).rounded(.down))
        let s = total - day * 86_400
        let text = s % 60 == 0 ? String(format: "%02d:%02d", s / 3600, s % 3600 / 60)
            : String(format: "%02d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60)
        return (text, day)
    }

    /// "2 h 45 min", "−30 min", and "2:45" for the clipboard.
    static func span(_ seconds: Decimal) -> (text: String, copy: String) {
        let total = NSDecimalNumber(decimal: seconds).intValue
        let sign = total < 0 ? "−" : "", a = abs(total)
        let h = a / 3600, m = a % 3600 / 60, s = a % 60
        var parts: [String] = []
        if h > 0 { parts.append("\(h) h") }
        if m > 0 { parts.append("\(m) min") }
        if s > 0 || parts.isEmpty { parts.append("\(s) s") }
        let copy = s == 0 ? String(format: "%@%d:%02d", sign, h, m) : String(format: "%@%d:%02d:%02d", sign, h, m, s)
        return (sign + parts.joined(separator: " "), copy)
    }
}
