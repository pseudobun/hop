import Foundation

/// Small expression evaluator: `+ − × ÷ ^ %`, parentheses, functions, `pi`/`e`.
/// Integer powers stay exact in `Decimal`; transcendental functions go through `Double`.
nonisolated enum Calculator {
    enum CalcError: Error, Equatable { case syntax, divisionByZero, domain }

    /// Returns a result only for inputs that look like a calculation (an operator,
    /// function or parenthesis next to a number), so plain words never produce a row.
    static func evaluateIfExpression(_ input: String) -> Decimal? {
        let s = input.trimmingCharacters(in: .whitespaces)
        guard s.contains(where: \.isNumber) || s.lowercased().contains("pi") || s.contains("π") else { return nil }
        guard s.contains(where: { "+-−*×/÷^%()".contains($0) }) || functionNames.contains(where: { s.lowercased().contains($0 + "(") })
        else { return nil }
        return try? evaluate(s)
    }

    static func evaluate(_ input: String) throws -> Decimal {
        var parser = Parser(tokens: try tokenize(input))
        let node = try parser.expression(0)
        guard parser.isAtEnd else { throw CalcError.syntax }
        return try node.eval()
    }

    /// The input as hop understood it, typeset: `1280*1,2+15%` → `1280 × 1,2 + 15%`.
    static func pretty(_ input: String, locale: Locale = .current) -> String {
        guard let tokens = try? tokenize(input) else { return input }
        var out = ""
        var previous: Token?
        for t in tokens {
            switch t {
            case .number(let d):
                out += format(d, locale: locale)
            case .ident(let name):
                if case .number? = previous { out += " " }
                out += name == "pi" ? "π" : name
            case .op(let c):
                let unary: Bool = switch previous {
                case nil, .op?, .lparen?: c != "%"
                default: false
                }
                if c == "%" { out += "%" }
                else if unary { out += c == "-" ? "−" : String(c) }
                else {
                    let glyph = switch c {
                    case "*": "×"
                    case "/": "÷"
                    case "-": "−"
                    default: String(c)
                    }
                    out += c == "^" ? "^" : " \(glyph) "
                }
            case .lparen: out += "("
            case .rparen: out += ")"
            }
            previous = t
        }
        return out
    }

    /// Plain string for the clipboard and the result row.
    static func format(_ value: Decimal, locale: Locale = .current) -> String {
        var v = value, rounded = Decimal()
        NSDecimalRound(&rounded, &v, 10, .plain)
        let f = NumberFormatter()
        f.locale = locale
        f.numberStyle = .decimal
        f.usesGroupingSeparator = false
        f.maximumFractionDigits = 10
        f.minimumFractionDigits = 0
        return f.string(from: rounded as NSDecimalNumber) ?? "\(rounded)"
    }

    // MARK: - Tokens

    enum Token: Equatable { case number(Decimal), ident(String), op(Character), lparen, rparen }

    static let functionNames = ["sqrt", "sin", "cos", "tan", "log", "ln", "abs"]

    static func tokenize(_ input: String) throws -> [Token] {
        var tokens: [Token] = []
        let chars = Array(input)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch.isWhitespace { i += 1; continue }
            if startsNumber(chars, at: i) {
                let (d, end) = try scanNumber(chars, at: i)
                tokens.append(.number(d))
                i = end
                continue
            }
            if ch.isLetter || ch == "π" {
                var j = i, text = ""
                while j < chars.count, chars[j].isLetter || chars[j] == "π" { text.append(chars[j]); j += 1 }
                tokens.append(.ident(text.lowercased()))
                i = j
                continue
            }
            switch ch {
            case "+": tokens.append(.op("+"))
            case "-", "−": tokens.append(.op("-"))
            case "*", "×": tokens.append(.op("*"))
            case "/", "÷": tokens.append(.op("/"))
            case "^": tokens.append(.op("^"))
            case "%": tokens.append(.op("%"))
            case "(": tokens.append(.lparen)
            case ")": tokens.append(.rparen)
            default: throw CalcError.syntax
            }
            i += 1
        }
        return tokens
    }

    // MARK: - Words

    /// Natural phrasing as an expression: "what is 20 percent of 100" → "20% of 100",
    /// "20% off 100" → "(100) - 20%", "15% tip on 80" → "(80) + 15%", "half of 100" → "(0.5) of 100",
    /// "5 times 3" → "5 * 3", "square root of 16" → "sqrt(16)", "2+2=" → "2+2".
    static func naturalLanguage(_ input: String) -> String {
        var s = input.trimmingCharacters(in: .whitespaces)
        while s.hasSuffix("?") || s.hasSuffix("=") { s.removeLast() }
        s = s.trimmingCharacters(in: .whitespaces)
        let lower = s.lowercased()
        for p in ["what is ", "what's ", "whats ", "how much is ", "calculate ", "koliko je ", "koliko znaša ", "izračunaj ", "izracunaj "]
        where lower.hasPrefix(p) {
            s = String(s.dropFirst(p.count))
            break
        }
        s = s.replacing(/(?i)\s*\b(?:per ?cent|percent|procent(?:ov|a|e|i)?|odstot(?:ek|kov|ka|ke|ki))\b/, with: "%")
        let fractions: [String: String] = [
            "half": "0.5", "polovica": "0.5", "polovico": "0.5", "pol": "0.5", "third": "1/3", "tretjina": "1/3", "tretjino": "1/3",
            "quarter": "0.25", "četrtina": "0.25", "četrtino": "0.25", "cetrtina": "0.25", "cetrtino": "0.25",
        ]
        s = s.replacing(/(?i)\b(?:a\s+|one\s+)?(half|third|quarter|polovica|polovico|pol|tretjina|tretjino|četrtina|četrtino|cetrtina|cetrtino)\s+(of|od)\b/) {
            "(\(fractions[String($0.1).lowercased()] ?? "1")) \($0.2)"
        }
        s = s.replacing(/(?i)\b(?:square root|kvadratni koren)\s+(?:of\s+|iz\s+)?([\d.,]+)/) { "sqrt(\($0.1))" }
        let words: [(Regex<Substring>, String)] = [
            (/(?i)\s+(?:times|multiplied by|krat|pomnoženo z|pomnozeno z)\s+/, " * "),
            (/(?i)\s+(?:divided by|deljeno z|deljeno s|deljeno)\s+/, " / "),
            (/(?i)\s+(?:plus)\s+/, " + "),
            (/(?i)\s+(?:minus)\s+/, " - "),
        ]
        for (r, op) in words { s = s.replacing(r, with: op) }
        // "20% off 100", "15% tip on 80", "20% popust na 100"
        if let m = s.wholeMatch(of: /(?i)(.+?%)\s+(?:off(?: of)?|discount on|discount off|less than|popusta? na|popusta? od|manj kot|manj od)\s+(.+)/) {
            s = "(\(m.2)) - \(m.1)"
        } else if let m = s.wholeMatch(of: /(?i)(.+?%)\s+(?:tip on|tip for|more than|on top of|markup on|napitnine na|napitnine od|več kot|vec kot|pribitka na)\s+(.+)/) {
            s = "(\(m.2)) + \(m.1)"
        }
        return s
    }

    // MARK: - Numbers

    static func isDigit(_ c: Character) -> Bool { c.isASCII && c.isNumber }

    /// A digit, or a decimal separator right before one (".5", ",5").
    static func startsNumber(_ chars: [Character], at i: Int) -> Bool {
        isDigit(chars[i]) || ((chars[i] == "." || chars[i] == ",") && i + 1 < chars.count && isDigit(chars[i + 1]))
    }

    /// The number at `start` and where it ends: "12", "1,5", "1.5", "1.250,50", "1,250.50", "1.250.000".
    static func scanNumber(_ chars: [Character], at start: Int) throws -> (value: Decimal, end: Int) {
        var j = start, text = ""
        while j < chars.count {
            let c = chars[j]
            if isDigit(c) { text.append(c) }
            else if c == "." || c == ",", j + 1 < chars.count, isDigit(chars[j + 1]) { text.append(c) }
            else { break }
            j += 1
        }
        guard let value = parseNumber(text) else { throw CalcError.syntax }
        return (value, j)
    }

    /// One separator, "." or ",", is the decimal point. With both, the later one is and the other
    /// groups thousands; one repeated groups thousands. Groups must have three digits.
    static func parseNumber(_ raw: String) -> Decimal? {
        let commas = raw.filter { $0 == "," }.count, dots = raw.filter { $0 == "." }.count
        var decimal: Character?, group: Character?
        if commas > 0 && dots > 0 {
            decimal = raw.lastIndex(of: ",")! > raw.lastIndex(of: ".")! ? "," : "."
            group = decimal == "," ? "." : ","
            guard raw.filter({ $0 == decimal }).count == 1 else { return nil }
        } else if commas + dots == 1 {
            decimal = commas == 1 ? "," : "."
        } else if commas + dots > 1 {
            group = commas > 0 ? "," : "."
        }
        var whole = raw, fraction = ""
        if let decimal, let r = raw.lastIndex(of: decimal) {
            whole = String(raw[..<r])
            fraction = String(raw[raw.index(after: r)...])
        }
        if let group {
            let parts = whole.split(separator: group, omittingEmptySubsequences: false)
            guard parts.count > 1, (1...3).contains(parts[0].count), parts.dropFirst().allSatisfy({ $0.count == 3 }) else { return nil }
            whole = parts.joined()
        }
        guard whole.allSatisfy(isDigit), fraction.allSatisfy(isDigit), !(whole + fraction).isEmpty else { return nil }
        let text = fraction.isEmpty ? whole : "\(whole.isEmpty ? "0" : whole).\(fraction)"
        return Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))
    }

    // MARK: - AST

    indirect enum Node {
        case number(Decimal)
        case negate(Node)
        case percent(Node)
        case binary(Character, Node, Node)
        case call(String, Node)

        func eval() throws -> Decimal {
            switch self {
            case .number(let d): return d
            case .negate(let n): return -(try n.eval())
            case .percent(let n): return try n.eval() / 100
            case .binary(let op, let l, let r):
                let a = try l.eval()
                // `a ± b%` means a ± a·b/100.
                if op == "+" || op == "-", case .percent(let inner) = r {
                    let delta = a * (try inner.eval()) / 100
                    return op == "+" ? a + delta : a - delta
                }
                let b = try r.eval()
                switch op {
                case "+": return a + b
                case "-": return a - b
                case "*": return a * b
                case "/":
                    guard b != 0 else { throw CalcError.divisionByZero }
                    return a / b
                case "^": return try power(a, b)
                default: throw CalcError.syntax
                }
            case .call(let name, let arg):
                let x = try arg.eval()
                let d = NSDecimalNumber(decimal: x).doubleValue
                let result: Double
                switch name {
                case "sqrt":
                    guard d >= 0 else { throw CalcError.domain }
                    result = d.squareRoot()
                case "sin": result = sin(d)
                case "cos": result = cos(d)
                case "tan": result = tan(d)
                case "log":
                    guard d > 0 else { throw CalcError.domain }
                    result = log10(d)
                case "ln":
                    guard d > 0 else { throw CalcError.domain }
                    result = log(d)
                case "abs": return x < 0 ? -x : x
                default: throw CalcError.syntax
                }
                guard result.isFinite else { throw CalcError.domain }
                return roundedDecimal(result)
            }
        }
    }

    static func power(_ a: Decimal, _ b: Decimal) throws -> Decimal {
        var b = b, rounded = Decimal()
        NSDecimalRound(&rounded, &b, 0, .plain)
        if rounded == b, abs(NSDecimalNumber(decimal: b).doubleValue) <= 1000 {
            let n = NSDecimalNumber(decimal: b).intValue
            if n >= 0 { return pow(a, n) }
            let p = pow(a, -n)
            guard p != 0 else { throw CalcError.divisionByZero }
            return 1 / p
        }
        let r = Foundation.pow(NSDecimalNumber(decimal: a).doubleValue, NSDecimalNumber(decimal: b).doubleValue)
        guard r.isFinite else { throw CalcError.domain }
        return roundedDecimal(r)
    }

    static func roundedDecimal(_ d: Double) -> Decimal {
        var v = Decimal(string: String(format: "%.15g", d), locale: Locale(identifier: "en_US_POSIX")) ?? Decimal(d)
        var out = Decimal()
        NSDecimalRound(&out, &v, 12, .plain)
        return out
    }

    // MARK: - Pratt parser

    struct Parser {
        let tokens: [Token]
        var pos = 0
        var isAtEnd: Bool { pos >= tokens.count }

        mutating func next() -> Token? {
            guard pos < tokens.count else { return nil }
            defer { pos += 1 }
            return tokens[pos]
        }

        func peek() -> Token? { pos < tokens.count ? tokens[pos] : nil }

        static func infixPower(_ op: Character) -> (left: Int, right: Int)? {
            switch op {
            case "+", "-": (10, 11)
            case "*", "/": (20, 21)
            case "^": (41, 40) // right-associative, binds tighter than prefix minus
            default: nil
            }
        }

        mutating func expression(_ minPower: Int) throws -> Node {
            var lhs = try prefix()
            while let token = peek() {
                if case .op("%") = token {
                    guard 50 >= minPower else { break }
                    pos += 1
                    lhs = .percent(lhs)
                    continue
                }
                guard case .op(let op) = token, let p = Self.infixPower(op), p.left >= minPower else { break }
                pos += 1
                let rhs = try expression(p.right)
                lhs = .binary(op, lhs, rhs)
            }
            return lhs
        }

        mutating func prefix() throws -> Node {
            guard let token = next() else { throw CalcError.syntax }
            switch token {
            case .number(let d): return .number(d)
            case .op("-"): return .negate(try expression(30))
            case .op("+"): return try expression(30)
            case .lparen:
                let inner = try expression(0)
                guard case .rparen? = next() else { throw CalcError.syntax }
                return inner
            case .ident(let name):
                if name == "pi" || name == "π" { return .number(Decimal(string: "3.14159265358979323846264338327950288")!) }
                if name == "e" { return .number(Decimal(string: "2.71828182845904523536028747135266250")!) }
                guard Calculator.functionNames.contains(name), case .lparen? = next() else { throw CalcError.syntax }
                let arg = try expression(0)
                guard case .rparen? = next() else { throw CalcError.syntax }
                return .call(name, arg)
            default:
                throw CalcError.syntax
            }
        }
    }
}
