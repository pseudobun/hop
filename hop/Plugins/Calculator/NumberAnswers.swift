import Foundation

/// Smaller answers about numbers: bases ("255 in hex", "0xff", "0b1010 to dec"), Roman numerals
/// ("2026 in roman", "roman MMXXVI"), percentage questions ("20 is what % of 80", "% change from
/// 80 to 100", "koliko % je 20 od 80") and VAT ("100 € + ddv", "122 € brez ddv", "vat of 100").
nonisolated enum NumberAnswers {
    struct Answer: Equatable {
        let kind: String
        let expression: String
        let result: String
        let left: String
        let right: String
        /// What the card shows, when it differs from `result`.
        var display: String?
    }

    static func answer(_ input: String, locale: Locale = .current) -> Answer? {
        var q = input.trimmingCharacters(in: .whitespaces).lowercased()
        while q.hasSuffix("?") { q.removeLast() }
        q = q.replacing(/\s+/, with: " ")
        guard q.count >= 3, q.count < 100 else { return nil }
        return base(q) ?? roman(q) ?? percent(q, locale: locale) ?? vat(q, locale: locale)
    }

    // MARK: - Bases

    private static let bases: [String: Int] = [
        "hex": 16, "hexadecimal": 16, "heks": 16, "bin": 2, "binary": 2, "binarno": 2, "oct": 8, "octal": 8, "oktalno": 8,
        "dec": 10, "decimal": 10, "decimalno": 10, "desetiško": 10,
    ]
    private static let baseNames = [16: "Hexadecimal", 2: "Binary", 8: "Octal", 10: "Decimal"]

    /// "0xff", "0b1010", "0o17", "#ff" is a colour, not here; "255" with a target.
    static func integer(_ s: String) -> (Int, base: Int)? {
        let t = s.replacingOccurrences(of: "_", with: "")
        for (prefix, radix) in [("0x", 16), ("0b", 2), ("0o", 8)] where t.hasPrefix(prefix) {
            return Int(t.dropFirst(2), radix: radix).map { ($0, radix) }
        }
        return Int(t).map { ($0, 10) }
    }

    static func format(_ n: Int, base: Int) -> String {
        let sign = n < 0 ? "-" : ""
        let digits = String(abs(n), radix: base).uppercased()
        switch base {
        case 16: return "\(sign)0x\(digits)"
        case 2: return "\(sign)0b\(digits)"
        case 8: return "\(sign)0o\(digits)"
        default: return String(n)
        }
    }

    private static func base(_ q: String) -> Answer? {
        var source = q, target: Int?
        if let m = q.wholeMatch(of: /(.+?)\s+(?:in|to|as|v|na|=)\s+([a-zčšž]+)/) {
            guard let b = bases[String(m.2)] else { return nil }
            source = String(m.1)
            target = b
        }
        guard let (n, from) = integer(source.trimmingCharacters(in: .whitespaces)) else { return nil }
        // A plain number only with a target; a literal alone goes to decimal (hex for decimals).
        guard target != nil || from != 10 else { return nil }
        let to = target ?? (from == 10 ? 16 : 10)
        guard to != from else { return nil }
        let others = [10, 16, 2].filter { $0 != to }.map { format(n, base: $0) }.joined(separator: " · ")
        return Answer(kind: "Number", expression: format(n, base: from), result: format(n, base: to),
                      left: baseNames[from]!, right: "\(baseNames[to]!) · \(others)")
    }

    // MARK: - Roman numerals

    private static let romanValues: [(Int, String)] = [
        (1000, "M"), (900, "CM"), (500, "D"), (400, "CD"), (100, "C"), (90, "XC"), (50, "L"), (40, "XL"), (10, "X"), (9, "IX"),
        (5, "V"), (4, "IV"), (1, "I"),
    ]

    static func roman(_ n: Int) -> String? {
        guard (1...3999).contains(n) else { return nil }
        var n = n, out = ""
        for (v, s) in romanValues { while n >= v { out += s; n -= v } }
        return out
    }

    /// Only canonical numerals ("IIII" is not one).
    static func fromRoman(_ s: String) -> Int? {
        let t = s.uppercased()
        guard !t.isEmpty, t.allSatisfy({ "MDCLXVI".contains($0) }) else { return nil }
        var rest = Substring(t), n = 0
        for (v, sym) in romanValues {
            while rest.hasPrefix(sym) { n += v; rest = rest.dropFirst(sym.count) }
        }
        return rest.isEmpty && roman(n) == t ? n : nil
    }

    private static func roman(_ q: String) -> Answer? {
        if let m = q.wholeMatch(of: /(\d+)\s+(?:in|to|as|v)\s+(?:roman|roman numerals?|rimsko|rimske številke)/), let n = Int(m.1), let r = roman(n) {
            return Answer(kind: "Number", expression: String(n), result: r, left: "Decimal", right: "Roman numeral")
        }
        if let m = q.wholeMatch(of: /(?:roman|rimsko)\s+([a-z]+)/) ?? q.wholeMatch(of: /([a-z]+)\s+(?:in|to|as|v)\s+(?:dec|decimal|number|arabic|decimalno)/),
           let n = fromRoman(String(m.1)) {
            return Answer(kind: "Number", expression: String(m.1).uppercased(), result: String(n), left: "Roman numeral", right: "Decimal")
        }
        return nil
    }

    // MARK: - Percentages

    private static func number(_ s: String) -> Decimal? {
        let t = s.trimmingCharacters(in: .whitespaces)
        if let d = Calculator.parseNumber(t) { return d }
        return try? Calculator.evaluate(t)
    }

    private static func percentText(_ d: Decimal, signed: Bool, locale: Locale) -> String {
        let text = Calculator.format(d, locale: locale)
        return (signed && d > 0 ? "+" : "") + text + " %"
    }

    private static func percent(_ q: String, locale: Locale) -> Answer? {
        let n = #"(-?[\d.,]+)"#
        // 20 is what % of 80 / what % of 80 is 20 / 20 of 80 in % / koliko % je 20 od 80
        let partOfWhole: [Regex<(Substring, Substring, Substring)>] = [
            try! Regex(#"\#(n)\s+is\s+what\s+(?:%|percent)\s+of\s+\#(n)"#),
            try! Regex(#"\#(n)\s+(?:of|od)\s+\#(n)\s+(?:in|as|v)\s+(?:%|percent|procentih|odstotkih)"#),
            try! Regex(#"(?:koliko|kolikšen)\s+(?:%|procentov|odstotkov)\s+(?:je|predstavlja)\s+\#(n)\s+od\s+\#(n)"#),
            try! Regex(#"\#(n)\s*/\s*\#(n)\s+(?:in|as|v)\s+(?:%|percent)"#),
        ]
        for r in partOfWhole {
            if let m = q.wholeMatch(of: r), let part = number(String(m.1)), let whole = number(String(m.2)), whole != 0 {
                let p = part / whole * 100
                return Answer(kind: "Calculator", expression: "\(fmt(part, locale)) of \(fmt(whole, locale))", result: Calculator.format(p, locale: locale),
                              left: "Share", right: "Percent", display: percentText(p, signed: false, locale: locale))
            }
        }
        if let m = q.wholeMatch(of: try! Regex<(Substring, Substring, Substring)>(#"what\s+(?:%|percent)\s+of\s+\#(n)\s+is\s+\#(n)"#)),
           let whole = number(String(m.1)), let part = number(String(m.2)), whole != 0 {
            let p = part / whole * 100
            return Answer(kind: "Calculator", expression: "\(fmt(part, locale)) of \(fmt(whole, locale))", result: Calculator.format(p, locale: locale),
                          left: "Share", right: "Percent", display: percentText(p, signed: false, locale: locale))
        }
        // % change from 80 to 100 / from 80 to 100 in % / sprememba od 80 do 100
        let changes: [Regex<(Substring, Substring, Substring)>] = [
            try! Regex(#"(?:%|percent(?:age)?)\s+(?:change|increase|decrease|difference)\s+(?:from\s+)?\#(n)\s+(?:to|->|→)\s+\#(n)"#),
            try! Regex(#"(?:from\s+)?\#(n)\s+(?:to|->|→)\s+\#(n)\s+(?:in|as)\s+(?:%|percent)"#),
            try! Regex(#"(?:sprememba|razlika|rast|padec)\s+(?:v\s+%\s+)?od\s+\#(n)\s+do\s+\#(n)"#),
            try! Regex(#"od\s+\#(n)\s+do\s+\#(n)\s+v\s+(?:%|procentih|odstotkih)"#),
        ]
        for r in changes {
            if let m = q.wholeMatch(of: r), let a = number(String(m.1)), let b = number(String(m.2)), a != 0 {
                let p = (b - a) / abs(a) * 100
                return Answer(kind: "Calculator", expression: "\(fmt(a, locale)) → \(fmt(b, locale))", result: Calculator.format(p, locale: locale),
                              left: "Change", right: p < 0 ? "Decrease" : "Increase", display: percentText(p, signed: true, locale: locale))
            }
        }
        // 25 is 20% of what / 20 % od česa je 25
        if let m = q.wholeMatch(of: try! Regex<(Substring, Substring, Substring)>(#"\#(n)\s+is\s+\#(n)\s*%\s+of\s+what"#)),
           let part = number(String(m.1)), let p = number(String(m.2)), p != 0 {
            let whole = part / p * 100
            return Answer(kind: "Calculator", expression: "\(fmt(part, locale)) = \(fmt(p, locale)) %", result: Calculator.format(whole, locale: locale),
                          left: "Part", right: "Whole")
        }
        return nil
    }

    private static func fmt(_ d: Decimal, _ locale: Locale) -> String { Calculator.format(d, locale: locale) }

    // MARK: - VAT

    /// Slovenian standard VAT; "9,5 % ddv" or "vat 20%" picks another rate.
    static let defaultVAT: Decimal = 22

    private static func vat(_ q: String, locale: Locale) -> Answer? {
        guard let m = q.firstMatch(of: /\b(ddv|vat|davek|tax)\b/) else { return nil }
        var rate = defaultVAT
        var rest = q
        if let r = q.firstMatch(of: /(\d+(?:[.,]\d+)?)\s*%/), let v = Calculator.parseNumber(String(r.1)) {
            rate = v
            rest.removeSubrange(r.range)
        }
        let word = String(m.1)
        rest = rest.replacingOccurrences(of: word, with: " ")
        enum Mode { case add, remove, amountOf, amountIn }
        var mode: Mode?
        // Order matters: "brez" / "without" / "excl" before "z" / "with".
        let patterns: [(Regex<Substring>, Mode)] = [
            (/\b(?:brez|without|excl(?:uding)?|ex|net|neto|minus|odštej)\b|-/, .remove),
            (/\b(?:z|s|with|incl(?:uding)?|plus|gross|bruto|dodaj|prištej)\b|\+/, .add),
            (/^\s*(?:of|od|from|na|for)\b|\b(?:of|od|na)\s*$/, .amountOf),
            (/\b(?:in|v)\b/, .amountIn),
        ]
        for (p, md) in patterns {
            if let r = rest.firstMatch(of: p) {
                mode = md
                rest.removeSubrange(r.range)
                break
            }
        }
        rest = rest.replacing(/\s+/, with: " ").trimmingCharacters(in: .whitespaces)
        // "100 €", "€100", "100 eur", "2 * 50 €"
        var marker = ""
        for sym in QuantityMath.currencySymbols where rest.contains(sym) {
            marker = String(sym)
            rest = rest.replacingOccurrences(of: String(sym), with: "")
        }
        if marker.isEmpty, let c = rest.firstMatch(of: /\b(eur|usd|gbp|chf|evrov|eurov)\b/) {
            marker = ["evrov": "EUR", "eurov": "EUR"][String(c.1)] ?? String(c.1).uppercased()
            rest.removeSubrange(c.range)
        }
        rest = rest.trimmingCharacters(in: .whitespaces)
        guard let mode, !rest.isEmpty, let amount = number(rest) else { return nil }
        let factor = 1 + rate / 100
        let value: Decimal, left: String, right: String
        switch mode {
        case .add: (value, left, right) = (amount * factor, "Net", "Gross · +\(fmt(rate, locale)) %")
        case .remove: (value, left, right) = (amount / factor, "Gross", "Net · −\(fmt(rate, locale)) %")
        case .amountOf: (value, left, right) = (amount * rate / 100, "Net", "VAT · \(fmt(rate, locale)) %")
        case .amountIn: (value, left, right) = (amount - amount / factor, "Gross", "VAT included · \(fmt(rate, locale)) %")
        }
        let money = moneyText(value, locale: locale)
        return Answer(kind: "Calculator", expression: q, result: money, left: left, right: right,
                      display: marker.isEmpty ? money : "\(money) \(marker)")
    }

    private static func moneyText(_ d: Decimal, locale: Locale) -> String {
        let f = NumberFormatter()
        f.locale = locale
        f.numberStyle = .decimal
        f.usesGroupingSeparator = true
        f.minimumFractionDigits = 2
        f.maximumFractionDigits = 2
        return f.string(from: d as NSDecimalNumber) ?? "\(d)"
    }
}
