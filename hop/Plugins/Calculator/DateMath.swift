import Foundation

/// Dates and durations, in English and Slovenian:
/// - relative: "tomorrow", "day after tomorrow", "in 3 weeks", "three days from now", "3 days ago",
///   "in 2 weeks and 3 days", "a week from now", "3 working days from now", "čez tri dni", "pred 2 dnevoma"
/// - from a date: "24.12. + 30 days", "tomorrow - 2 weeks", "3 days before christmas", "2 weeks after 1.3."
/// - named: "next friday", "next week", "next month", "this weekend", "end of month", "konec meseca",
///   "start of next year", "easter", "the 15th", "march 15th", "15. marca"
/// - with a time: "tomorrow at 15:00", "jutri ob 9", "in 3 days at 9am", "friday 17:30"
/// - counts: "days until christmas", "weeks until 1.3.", "months since 1.1.2020", "from 1.1. to 24.12.",
///   "2026-12-24 - today", "koliko dni do božiča"
/// - "week number", "week of 24.12.", "day of year", "unix time", "1767225600", "tomorrow in unix"
/// Small typos in the words are forgiven ("three dasy from now").
nonisolated enum DateMath {
    enum Answer: Equatable {
        /// A day (and whether a time of day matters).
        case date(Date, withTime: Bool)
        /// Whole days between two dates (positive = the second is later).
        case days(Int, from: Date, to: Date)
        /// Whole weeks, months, years, hours or minutes between two moments.
        case between(from: Date, to: Date, unit: Calendar.Component)
        case week(Int, year: Int, of: Date? = nil)
        case dayOfYear(Int, of: Date)
        /// Seconds since 1970 of a moment.
        case unix(Int, of: Date)
    }

    // MARK: - Vocabulary

    private static let units: [(names: [String], component: Calendar.Component, factor: Int)] = [
        (["second", "seconds", "sec", "secs", "s", "sekunda", "sekunde", "sekund", "sekundo", "sekundi"], .second, 1),
        (["minute", "minutes", "min", "mins", "minuta", "minut", "minuto", "minuti", "minutama", "minutah"], .minute, 1),
        (["hour", "hours", "h", "hr", "hrs", "ura", "uri", "ure", "ur", "uro", "urama", "urah"], .hour, 1),
        (["day", "days", "d", "dan", "dni", "dneva", "dnevi", "dnevoma", "dnevih", "dnevom", "dneh"], .day, 1),
        (["week", "weeks", "w", "wk", "wks", "teden", "tedna", "tedne", "tednov", "tednoma", "tedni", "tednih", "tednu"], .day, 7),
        (["fortnight", "fortnights"], .day, 14),
        (["month", "months", "mo", "mesec", "meseca", "mesece", "mesecev", "mesecema", "meseci", "mesecih", "mesecu"], .month, 1),
        (["quarter", "quarters", "četrtletje", "četrtletja"], .month, 3),
        (["year", "years", "y", "yr", "yrs", "leto", "leti", "leta", "let", "letoma", "letih", "letu"], .year, 1),
        (["decade", "decades", "desetletje", "desetletja", "desetletij"], .year, 10),
    ]

    private static func unit(_ word: String) -> (Calendar.Component, Int)? {
        units.first { $0.names.contains(word) }.map { ($0.component, $0.factor) }
    }

    private static let businessWords: Set<String> = [
        "working", "business", "work", "weekday", "weekdays", "delovni", "delovne", "delovnih", "delovna", "delovnega", "delovnima",
    ]

    private static let weekdays: [[String]] = [
        ["sunday", "sun", "nedelja", "nedeljo", "nedelje"], ["monday", "mon", "ponedeljek", "ponedeljka"],
        ["tuesday", "tue", "tues", "torek", "torka"], ["wednesday", "wed", "sreda", "sredo", "srede"],
        ["thursday", "thu", "thurs", "četrtek", "četrtka", "cetrtek"], ["friday", "fri", "petek", "petka"],
        ["saturday", "sat", "sobota", "soboto", "sobote"],
    ]

    private static let months: [[String]] = [
        ["january", "jan", "januar", "januarja"], ["february", "feb", "februar", "februarja"], ["march", "mar", "marec", "marca"],
        ["april", "apr", "aprila"], ["may", "maj", "maja"], ["june", "jun", "junij", "junija"], ["july", "jul", "julij", "julija"],
        ["august", "aug", "avgust", "avg", "avgusta"], ["september", "sep", "sept", "septembra"], ["october", "oct", "oktober", "okt", "oktobra"],
        ["november", "nov", "novembra"], ["december", "dec", "decembra"],
    ]

    private static let numberWords: [String: Int] = [
        "zero": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
        "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15, "sixteen": 16, "seventeen": 17, "eighteen": 18,
        "nineteen": 19, "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90,
        "hundred": 100, "dozen": 12, "couple": 2,
        "en": 1, "ena": 1, "eno": 1, "enega": 1, "enem": 1, "enim": 1, "dva": 2, "dve": 2, "dveh": 2, "dvema": 2,
        "tri": 3, "trije": 3, "treh": 3, "tremi": 3, "štiri": 4, "štirih": 4, "stiri": 4, "pet": 5, "petih": 5, "šest": 6, "šestih": 6,
        "sedem": 7, "sedmih": 7, "osem": 8, "osmih": 8, "devet": 9, "devetih": 9, "deset": 10, "desetih": 10, "enajst": 11,
        "dvanajst": 12, "petnajst": 15, "dvajset": 20, "trideset": 30, "par": 2,
    ]

    private static let tensWords: Set<String> = ["twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]

    private static let namedDays = [
        "today", "now", "danes", "zdaj", "sedaj", "tomorrow", "jutri", "yesterday", "včeraj", "vceraj", "overmorrow",
        "pojutrišnjem", "pojutrisnjem", "pojutri", "predvčerajšnjim", "christmas", "xmas", "božič", "bozic", "easter",
        "halloween", "silvestrovo", "valentinovo",
    ]

    private static let keywords = [
        "from", "now", "ago", "after", "before", "until", "till", "since", "next", "last", "this", "week", "month", "year",
        "weekend", "between", "number", "start", "beginning", "end", "unix", "timestamp", "epoch", "later", "naslednji",
        "prejšnji", "prihodnji", "konec", "začetek", "vikend", "teden", "mesec", "leto", "working", "business",
    ]

    /// Words a typo is corrected to.
    private static let vocabulary: Set<String> = {
        var v = Set(units.flatMap(\.names) + weekdays.flatMap { $0 } + months.flatMap { $0 } + namedDays + keywords)
        v.formUnion(numberWords.keys)
        v.formUnion(businessWords)
        return v.filter { $0.count >= 4 }
    }()

    // MARK: - Parsing

    static func parse(_ input: String, now: Date = Date(), calendar: Calendar = .current) -> Answer? {
        var q = input.trimmingCharacters(in: .whitespaces).lowercased()
        while q.hasSuffix("?") || q.hasSuffix("!") { q.removeLast() }
        q = q.replacing(/\s+/, with: " ")
        guard q.count >= 3 || q.allSatisfy(\.isNumber), q.count < 100 else { return nil }
        for prefix in ["what day is it ", "what day is ", "what date is ", "what's the date ", "which day is ", "when is ",
                       "kateri dan je ", "kdaj je ", "date of ", "datum "] where q.hasPrefix(prefix) {
            q = String(q.dropFirst(prefix.count))
            break
        }
        let ctx = Context(now: now, calendar: calendar)
        let words = numbersForWords(q)
        if let a = ctx.answer(words) { return a }
        // A lone short word is too easily another word ("weak" is no typo of "week").
        guard q.contains(" ") || q.count >= 6 else { return nil }
        let corrected = numbersForWords(correctingTypos(q))
        return corrected != words ? ctx.answer(corrected) : nil
    }

    /// "three days" → "3 days", "a week" → "1 week", "twenty-one" → "21", "a couple of days" → "2 days",
    /// "half an hour" → "0.5 hour", "pol ure" → "0.5 ure".
    static func numbersForWords(_ s: String) -> String {
        let words = s.replacing(/([a-z])-([a-z])/) { "\($0.1) \($0.2)" }.split(separator: " ").map(String.init)
        var out: [String] = []
        var i = 0
        while i < words.count {
            let w = words[i]
            let next = i + 1 < words.count ? words[i + 1] : nil
            if w == "half" || w == "pol" {
                out.append("0.5")
                i += 1
                while i < words.count, ["a", "an", "of"].contains(words[i]) { i += 1 }
                continue
            }
            if (w == "a" || w == "an"), let next, unit(next) != nil || next == "couple" || next == "dozen" || businessWords.contains(next) {
                if next != "couple" && next != "dozen" { out.append("1") }
                i += 1
                continue
            }
            if var n = numberWords[w], next != nil || w.count > 3 {
                i += 1
                // "twenty one"
                if tensWords.contains(w), i < words.count, let ones = numberWords[words[i]], (1...9).contains(ones) {
                    n += ones
                    i += 1
                }
                out.append(String(n))
                while i < words.count, ["of", "a"].contains(words[i]) { i += 1 } // "a couple of days"
                continue
            }
            out.append(w)
            i += 1
        }
        return out.joined(separator: " ")
    }

    /// Each word of four letters or more that isn't a known word but is close to exactly one, becomes
    /// it: one typo (a letter wrong, missing, extra or swapped) away, two for words of seven letters
    /// or more. "dasy" → "days", "tommorow" → "tomorrow".
    static func correctingTypos(_ s: String) -> String {
        s.split(separator: " ").map { part -> String in
            let w = String(part)
            guard w.count >= 4, w.allSatisfy(\.isLetter), !vocabulary.contains(w) else { return w }
            let limit = w.count >= 7 ? 2 : 1
            var best: (word: String, distance: Int)?, tie = false
            for v in vocabulary where v.first == w.first && abs(v.count - w.count) <= limit {
                let d = editDistance(w, v, limit: limit)
                guard d <= limit else { continue }
                if best == nil || d < best!.distance { best = (v, d); tie = false } else if d == best!.distance { tie = true }
            }
            guard let best, !tie else { return w }
            return best.word
        }.joined(separator: " ")
    }

    /// Optimal string alignment distance (Levenshtein plus swapped neighbours); anything over
    /// `limit` comes back as `limit + 1`.
    static func editDistance(_ a: String, _ b: String, limit: Int) -> Int {
        let x = Array(a), y = Array(b)
        guard abs(x.count - y.count) <= limit else { return limit + 1 }
        var d = Array(repeating: Array(repeating: 0, count: y.count + 1), count: x.count + 1)
        for i in 0...x.count { d[i][0] = i }
        for j in 0...y.count { d[0][j] = j }
        for i in stride(from: 1, through: x.count, by: 1) {
            for j in stride(from: 1, through: y.count, by: 1) {
                let cost = x[i - 1] == y[j - 1] ? 0 : 1
                d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + cost)
                if i > 1, j > 1, x[i - 1] == y[j - 2], x[i - 2] == y[j - 1] { d[i][j] = min(d[i][j], d[i - 2][j - 2] + 1) }
            }
        }
        return min(d[x.count][y.count], limit + 1)
    }

    /// A duration: "3 days", "1 week 2 days", "2 weeks and 3 days", "1,5 h", "0.5 hour", "3 working days",
    /// "2 tedna in 3 dni". Fractions move to a smaller unit (1.5 days = 36 hours).
    struct Duration: Equatable {
        var parts: [(Calendar.Component, Int)] = []
        var businessDays = 0

        static func == (a: Duration, b: Duration) -> Bool {
            a.businessDays == b.businessDays && a.parts.map(\.1) == b.parts.map(\.1) && a.parts.map(\.0) == b.parts.map(\.0)
        }

        var hasTime: Bool { parts.contains { [.hour, .minute, .second].contains($0.0) } }

        func apply(to date: Date, sign: Int, calendar: Calendar) -> Date? {
            var d = date
            for (component, n) in parts {
                guard let next = calendar.date(byAdding: component, value: sign * n, to: d) else { return nil }
                d = next
            }
            var left = businessDays
            while left > 0 {
                guard let next = calendar.date(byAdding: .day, value: sign, to: d) else { return nil }
                d = next
                if !calendar.isDateInWeekend(d) { left -= 1 }
            }
            return d
        }
    }

    static func duration(_ s: String) -> Duration? {
        let spaced = s.replacing(/(\d)([a-zčšž])/) { "\($0.1) \($0.2)" }.replacingOccurrences(of: ", ", with: " , ")
        let words = spaced.split(separator: " ").map(String.init).filter { !$0.isEmpty }
        var d = Duration()
        var i = 0
        while i < words.count {
            if !d.parts.isEmpty || d.businessDays > 0, ["and", "in", "&", ",", "+"].contains(words[i]) { i += 1; continue }
            guard let raw = Calculator.parseNumber(words[i]).map({ NSDecimalNumber(decimal: $0).doubleValue }),
                  raw >= 0, raw < 1_000_000, i + 1 < words.count else { return nil }
            i += 1
            var business = false
            if businessWords.contains(words[i]) { business = true; i += 1 }
            guard i < words.count, let (component, factor) = unit(words[i]) else { return nil }
            i += 1
            if business {
                guard component == .day, factor == 1, raw == raw.rounded() else { return nil }
                d.businessDays += Int(raw)
                continue
            }
            guard let (c, n) = whole(raw * Double(factor), component) else { return nil }
            d.parts.append((c, n))
        }
        return d.parts.isEmpty && d.businessDays == 0 ? nil : d
    }

    /// 1.5 days → 36 hours; nil when no smaller unit makes it whole.
    private static func whole(_ value: Double, _ component: Calendar.Component) -> (Calendar.Component, Int)? {
        var v = value, c = component
        let finer: [Calendar.Component: (Calendar.Component, Double)] = [
            .year: (.month, 12), .day: (.hour, 24), .hour: (.minute, 60), .minute: (.second, 60),
        ]
        while abs(v - v.rounded()) > 1e-9 {
            guard let (f, k) = finer[c] else { return nil }
            v *= k
            c = f
        }
        return (c, Int(v.rounded()))
    }

    private struct Context {
        let now: Date
        let calendar: Calendar
        var today: Date { calendar.startOfDay(for: now) }

        func answer(_ q: String) -> Answer? {
            // Week and day of the year
            if ["week number", "week", "current week", "week no", "teden", "kateri teden", "kateri teden je", "številka tedna"].contains(q) {
                return week(of: now, isToday: true)
            }
            if let m = q.wholeMatch(of: /(?:week(?: number| no)?(?: of)?|teden|kateri teden je)\s+(.+)/), let d = moment(String(m.1))?.date {
                return week(of: d, isToday: false)
            }
            if ["day of year", "day of the year", "dan v letu", "kateri dan v letu"].contains(q) {
                return .dayOfYear(calendar.ordinality(of: .day, in: .year, for: now) ?? 0, of: today)
            }
            if let m = q.wholeMatch(of: /day of(?: the)? year(?: of)?\s+(.+)/), let d = moment(String(m.1))?.date {
                return .dayOfYear(calendar.ordinality(of: .day, in: .year, for: d) ?? 0, of: d)
            }
            // Unix time
            if ["unix", "unix time", "unix timestamp", "timestamp", "epoch", "epoch time", "current timestamp", "now in unix"].contains(q) {
                return .unix(Int(now.timeIntervalSince1970), of: now)
            }
            if let m = q.wholeMatch(of: /(.+?)\s+(?:in|to|as|v)\s+(?:unix|timestamp|epoch)(?: time| timestamp)?/), let t = moment(String(m.1)) {
                return .unix(Int(t.date.timeIntervalSince1970), of: t.date)
            }
            if let m = q.wholeMatch(of: /@?(\d{9,13})/), let n = Double(m.1) {
                let seconds = m.1.count == 13 ? n / 1000 : n
                guard m.1.count == 13 || m.1.count <= 10, (978_307_200...4_102_444_800).contains(seconds) else { return nil }
                return .date(Date(timeIntervalSince1970: seconds), withTime: true)
            }
            // How long until / since
            if let m = q.wholeMatch(of: /(?:how many\s+|koliko\s+)?(days|weeks|months|years|hours|minutes|dni|dnevov|tednov|tedne|mesecev|let|ur|minut)\s+(?:are\s+)?(?:there\s+|left\s+)?(until|till|to|before|do|since|from|after|od)\s+(.+)/),
               let t = moment(String(m.3)) {
                let since = ["since", "from", "after", "od"].contains(String(m.2))
                let unitWord = String(m.1)
                let component: Calendar.Component = switch unitWord {
                case "weeks", "tednov", "tedne": .weekOfYear
                case "months", "mesecev": .month
                case "years", "let": .year
                case "hours", "ur": .hour
                case "minutes", "minut": .minute
                default: .day
                }
                let (from, to) = since ? (t.date, now) : (now, t.date)
                if component == .day {
                    return since ? .days(days(t.date, today), from: t.date, to: today) : .days(days(today, t.date), from: today, to: t.date)
                }
                return .between(from: from, to: to, unit: component)
            }
            if let m = q.wholeMatch(of: /(?:how long|time|koliko časa|koliko casa)\s+(?:is it\s+|is left\s+)?(?:until|till|to|do)\s+(.+)/), let t = moment(String(m.1)) {
                return t.withTime ? .between(from: now, to: t.date, unit: .hour) : .days(days(today, t.date), from: today, to: t.date)
            }
            if let m = q.wholeMatch(of: /(?:between|from|od)\s+(.+?)\s+(?:and|to|until|till|do|in)\s+(.+)/),
               let a = moment(String(m.1)), let b = moment(String(m.2)) {
                return .days(days(a.date, b.date), from: a.date, to: b.date)
            }
            // <date> - <date>
            if let m = q.wholeMatch(of: /(.+?)\s+-\s+(.+)/), duration(String(m.2)) == nil,
               let a = moment(String(m.1)), let b = moment(String(m.2)) {
                return .days(days(b.date, a.date), from: b.date, to: a.date)
            }
            if let t = moment(q) {
                // A date on its own is worth showing only when named or written as one; bare numbers are not.
                if !(q.contains(where: \.isLetter) || q.filter({ $0 == "." || $0 == "-" || $0 == "/" }).count >= 2 || q.contains("+")) {
                    return nil
                }
                return .date(t.date, withTime: t.withTime)
            }
            return nil
        }

        private func week(of d: Date, isToday: Bool) -> Answer {
            .week(calendar.component(.weekOfYear, from: d), year: calendar.component(.yearForWeekOfYear, from: d), of: isToday ? nil : d)
        }

        private func days(_ a: Date, _ b: Date) -> Int {
            calendar.dateComponents([.day], from: calendar.startOfDay(for: a), to: calendar.startOfDay(for: b)).day ?? 0
        }

        /// A moment: a day with or without a time, maybe shifted by a duration.
        func moment(_ raw: String) -> (date: Date, withTime: Bool)? {
            let q = raw.trimmingCharacters(in: .whitespaces)
            guard !q.isEmpty else { return nil }
            // "<moment> at 15:00", "jutri ob 9", "friday 17:30"
            if let m = q.wholeMatch(of: /(.+?)\s+(?:at|ob|@|around|okoli)\s+(.+)/), let (h, mi) = timeOfDay(String(m.2), bare: true),
               let base = moment(String(m.1)) {
                return calendar.date(bySettingHour: h, minute: mi, second: 0, of: base.date).map { ($0, true) }
            }
            if let m = q.wholeMatch(of: /(.+?)\s+(\S+)/), let (h, mi) = timeOfDay(String(m.2), bare: false), let base = moment(String(m.1)) {
                return calendar.date(bySettingHour: h, minute: mi, second: 0, of: base.date).map { ($0, true) }
            }
            // "at 15:00", "ob 9": today
            if let m = q.wholeMatch(of: /(?:at|ob|@)\s+(.+)/), let (h, mi) = timeOfDay(String(m.1), bare: true) {
                return calendar.date(bySettingHour: h, minute: mi, second: 0, of: now).map { ($0, true) }
            }
            // <moment> +/- <duration>, split at each + or - in turn ("2026-12-24 - 1 week")
            for i in q.indices where q[i] == "+" || q[i] == "-" {
                let left = String(q[..<i]).trimmingCharacters(in: .whitespaces)
                let right = String(q[q.index(after: i)...]).trimmingCharacters(in: .whitespaces)
                guard !left.isEmpty, let dur = duration(right), let base = moment(left) else { continue }
                return dur.apply(to: base.date, sign: q[i] == "-" ? -1 : 1, calendar: calendar).map { ($0, base.withTime || dur.hasTime) }
            }
            // in <duration> / čez <duration> / <duration> from now / <duration> later
            if let m = q.wholeMatch(of: /(?:in|within|čez|cez|v)\s+(.+)/) ?? q.wholeMatch(of: /(.+?)\s+(?:from now|from today|later|hence|od zdaj|od danes|od sedaj)/),
               let dur = duration(String(m.1)) {
                return shifted(now, dur, sign: 1)
            }
            // <duration> ago / pred <duration>
            if let m = q.wholeMatch(of: /(.+?)\s+(?:ago|back|earlier|nazaj)/) ?? q.wholeMatch(of: /pred\s+(.+)/), let dur = duration(String(m.1)) {
                return shifted(now, dur, sign: -1)
            }
            // <duration> after / before <moment>
            if let m = q.wholeMatch(of: /(.+?)\s+(after|from|po|before|prior to|pred|until)\s+(.+)/), let dur = duration(String(m.1)),
               let base = moment(String(m.3)) {
                let sign = ["after", "from", "po"].contains(String(m.2)) ? 1 : -1
                return dur.apply(to: base.date, sign: sign, calendar: calendar).map { ($0, base.withTime || dur.hasTime) }
            }
            if let p = period(q) { return (p, false) }
            if let d = day(q) { return (d, false) }
            if ["now", "zdaj", "sedaj", "right now"].contains(q) { return (now, true) }
            return nil
        }

        private func shifted(_ base: Date, _ dur: Duration, sign: Int) -> (date: Date, withTime: Bool)? {
            let start = dur.hasTime ? base : calendar.startOfDay(for: base)
            return dur.apply(to: start, sign: sign, calendar: calendar).map { ($0, dur.hasTime) }
        }

        /// "15:00", "9am", "9 pm", "17h", "noon"; a bare "9" only after "at" / "ob".
        private func timeOfDay(_ s: String, bare: Bool) -> (Int, Int)? {
            if let t = TimeZones.clockTime(s) { return t }
            guard bare, let h = Int(s.trimmingCharacters(in: .whitespaces)), (0...23).contains(h) else { return nil }
            return (h, 0)
        }

        /// "next week", "this weekend", "end of month", "začetek naslednjega leta", …
        private func period(_ q: String) -> Date? {
            let next: Set<String> = ["next", "naslednji", "naslednje", "naslednjo", "prihodnji", "prihodnje", "prihodnjo", "naslednjega", "prihodnjega"]
            let last: Set<String> = ["last", "previous", "prejšnji", "prejšnje", "prejšnjo", "prejšnjega", "prejsnji", "lanski", "lansko"]
            let this: Set<String> = ["this", "ta", "to", "tega", "this coming", "current", "letošnje", "tekoči"]
            func shift(_ w: String?) -> Int? {
                guard let w else { return 0 }
                if next.contains(w) { return 1 }
                if last.contains(w) { return -1 }
                return this.contains(w) ? 0 : nil
            }
            func component(_ w: String) -> (Calendar.Component, Int)? {
                switch w {
                case "week", "teden", "tedna": (.weekOfYear, 1)
                case "month", "mesec", "meseca": (.month, 1)
                case "quarter", "četrtletje", "četrtletja": (.quarter, 3)
                case "year", "leto", "leta": (.year, 1)
                default: nil
                }
            }
            // next week, next month, prihodnje leto: the same day then
            if let m = q.wholeMatch(of: /(?:(\S+)\s+)?(week|month|year|teden|mesec|leto)/), m.1 != nil, let s = shift(m.1.map(String.init)), let (c, _) = component(String(m.2)) {
                return calendar.date(byAdding: c == .weekOfYear ? .day : c, value: c == .weekOfYear ? 7 * s : s, to: today)
            }
            if ["lani"].contains(q) { return calendar.date(byAdding: .year, value: -1, to: today) }
            // weekend: the Saturday
            if let m = q.wholeMatch(of: /(?:(\S+)\s+)?(?:weekend|vikend)/), let s = shift(m.1.map(String.init)) {
                let weekday = calendar.component(.weekday, from: today) // 1 = Sunday … 7 = Saturday
                var delta = (7 - weekday + 7) % 7 // to Saturday
                if weekday == 1 { delta = -1 } // on Sunday, this weekend began yesterday
                return calendar.date(byAdding: .day, value: delta + 7 * s, to: today)
            }
            // start / end of (this|next|last) week / month / quarter / year
            if let m = q.wholeMatch(of: /(start|beginning|begin|end|začetek|zacetek|konec|kraj)\s+(?:of\s+)?(?:the\s+)?(?:(\S+)\s+)?(week|month|quarter|year|tedna|meseca|četrtletja|leta)/),
               let s = shift(m.2.map(String.init)), let (c, step) = component(String(m.3)) {
                let unit: Calendar.Component = c == .quarter ? .month : c
                guard let base = calendar.date(byAdding: unit == .weekOfYear ? .day : unit, value: s * (unit == .weekOfYear ? 7 : step), to: today) else { return nil }
                let interval: DateInterval?
                if c == .quarter {
                    let month = calendar.component(.month, from: base), year = calendar.component(.year, from: base)
                    let first = ((month - 1) / 3) * 3 + 1
                    let start = calendar.date(from: DateComponents(year: year, month: first, day: 1))!
                    interval = DateInterval(start: start, end: calendar.date(byAdding: .month, value: 3, to: start)!)
                } else {
                    interval = calendar.dateInterval(of: c, for: base)
                }
                guard let interval else { return nil }
                let isEnd = ["end", "konec", "kraj"].contains(String(m.1))
                return isEnd ? calendar.date(byAdding: .day, value: -1, to: interval.end) : interval.start
            }
            return nil
        }

        /// One day: named ("today", "next friday", "christmas", "easter") or written ("24.12.", "2026-12-24",
        /// "dec 24", "24 december 2026", "march 15th", "15. marca", "the 15th").
        func day(_ raw: String) -> Date? {
            let s = raw.trimmingCharacters(in: .whitespaces)
            let year = calendar.component(.year, from: now)
            func nextOccurrence(month: Int, day: Int) -> Date? {
                guard var d = calendar.date(from: DateComponents(year: year, month: month, day: day)) else { return nil }
                if d < today { d = calendar.date(from: DateComponents(year: year + 1, month: month, day: day)) ?? d }
                return d
            }
            func plus(_ n: Int) -> Date? { calendar.date(byAdding: .day, value: n, to: today) }
            switch s {
            case "today", "danes", "now", "zdaj", "sedaj": return today
            case "tomorrow", "jutri": return plus(1)
            case "day after tomorrow", "the day after tomorrow", "overmorrow", "pojutrišnjem", "pojutrisnjem", "pojutri": return plus(2)
            case "yesterday", "včeraj", "vceraj": return plus(-1)
            case "day before yesterday", "the day before yesterday", "predvčerajšnjim", "predvcerajsnjim", "predvčeraj": return plus(-2)
            case "christmas", "xmas", "christmas day", "božič", "bozic", "božiču", "božiča": return nextOccurrence(month: 12, day: 25)
            case "christmas eve", "božični večer", "sveti večer": return nextOccurrence(month: 12, day: 24)
            case "boxing day", "dan samostojnosti", "dan samostojnosti in enotnosti", "štefanovo": return nextOccurrence(month: 12, day: 26)
            case "new year", "new year's day", "new years", "new years day", "novo leto": return calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1))
            case "new year's eve", "new years eve", "silvestrovo", "silvester": return nextOccurrence(month: 12, day: 31)
            case "halloween": return nextOccurrence(month: 10, day: 31)
            case "valentine's day", "valentines day", "valentinovo": return nextOccurrence(month: 2, day: 14)
            case "prešernov dan", "presernov dan", "kulturni praznik": return nextOccurrence(month: 2, day: 8)
            case "dan upora", "dan upora proti okupatorju": return nextOccurrence(month: 4, day: 27)
            case "praznik dela", "labour day", "labor day", "may day", "prvi maj": return nextOccurrence(month: 5, day: 1)
            case "dan državnosti", "dan drzavnosti": return nextOccurrence(month: 6, day: 25)
            case "marijino vnebovzetje", "veliki šmaren", "assumption": return nextOccurrence(month: 8, day: 15)
            case "dan reformacije", "reformation day": return nextOccurrence(month: 10, day: 31)
            case "dan spomina na mrtve", "all saints", "all saints' day", "vsi sveti": return nextOccurrence(month: 11, day: 1)
            case "easter", "easter sunday", "velika noč", "velika noc", "veliko noč": return easter(after: today)
            case "easter monday", "velikonočni ponedeljek": return easter(after: plus(-1) ?? today).flatMap { calendar.date(byAdding: .day, value: 1, to: $0) }
            case "good friday", "veliki petek": return easter(after: plus(2) ?? today).flatMap { calendar.date(byAdding: .day, value: -2, to: $0) }
            case "pentecost", "binkošti": return easter(after: plus(-49) ?? today).flatMap { calendar.date(byAdding: .day, value: 49, to: $0) }
            default: break
            }
            // (next|last|this) <weekday>, "v petek", "on friday", or a bare weekday (the next one)
            if let m = s.wholeMatch(of: /(?:(next|last|this|coming|naslednji|naslednjo|naslednjo|prihodnji|prihodnjo|prejšnji|prejšnjo|ta|to)\s+)?(?:on\s+|v\s+)?([a-zčšž]+)/),
               let wd = weekdays.firstIndex(where: { $0.contains(String(m.2)) }) {
                let current = calendar.component(.weekday, from: today) - 1
                var delta = (wd - current + 7) % 7
                switch m.1.map(String.init) {
                case "last", "prejšnji", "prejšnjo": delta = delta == 0 ? -7 : delta - 7
                case "next", "naslednji", "naslednjo", "prihodnji", "prihodnjo", "coming": if delta == 0 { delta = 7 }
                default: break
                }
                return plus(delta)
            }
            // 2026-12-24
            if let m = s.wholeMatch(of: /(\d{4})-(\d{1,2})-(\d{1,2})/) {
                return valid(Int(m.1)!, Int(m.2)!, Int(m.3)!)
            }
            // 24.12.2026, 24.12., 24/12/2026, 24. 12. 2026 (day first, as in Slovenia)
            if let m = s.wholeMatch(of: /(\d{1,2})\s?[.\/]\s?(\d{1,2})(?:\s?[.\/]\s?(\d{2,4}))?\.?/), let d = Int(m.1), let mo = Int(m.2),
               (1...31).contains(d), (1...12).contains(mo) {
                if let y = m.3.flatMap({ Int($0) }) { return valid(y < 100 ? 2000 + y : y, mo, d) }
                return nextOccurrence(month: mo, day: d)
            }
            // "the 15th", "15th": that day of this month, or the next month once it has passed
            if let m = s.wholeMatch(of: /(?:on\s+)?(?:the\s+)?(\d{1,2})(?:st|nd|rd|th)(?:\s+of\s+(?:the|this)\s+month)?/), let d = Int(m.1), (1...31).contains(d) {
                for offset in 0..<3 {
                    guard let month = calendar.date(byAdding: .month, value: offset, to: today) else { return nil }
                    let c = calendar.dateComponents([.year, .month], from: month)
                    if let date = valid(c.year!, c.month!, d), date >= today { return date }
                }
                return nil
            }
            // 24 dec [2026], dec 24 [2026], 24. december, march 15th, 15th of march
            let words = s.replacingOccurrences(of: ",", with: " ").replacingOccurrences(of: ".", with: " ")
                .replacing(/(\d)(st|nd|rd|th)\b/) { String($0.1) }
                .split(separator: " ").map(String.init).filter { $0 != "of" && $0 != "the" }
            if words.count >= 2, words.count <= 3 {
                var dayNumber: Int?, month: Int?, yearNumber: Int?
                for w in words {
                    if let n = Int(w) {
                        if n > 31 { yearNumber = n } else if dayNumber == nil { dayNumber = n } else { yearNumber = n }
                    } else if let i = months.firstIndex(where: { $0.contains(w) }) {
                        month = i + 1
                    } else {
                        return nil
                    }
                }
                if let d = dayNumber, let mo = month, (1...31).contains(d) {
                    if let y = yearNumber { return valid(y, mo, d) }
                    return nextOccurrence(month: mo, day: d)
                }
            }
            return nil
        }

        /// A real day only ("31.2." is not).
        private func valid(_ y: Int, _ m: Int, _ d: Int) -> Date? {
            guard let date = calendar.date(from: DateComponents(year: y, month: m, day: d)) else { return nil }
            let c = calendar.dateComponents([.year, .month, .day], from: date)
            return c.year == y && c.month == m && c.day == d ? date : nil
        }

        /// The next Easter Sunday on or after `date` (Gregorian; Anonymous algorithm).
        private func easter(after date: Date) -> Date? {
            let start = calendar.component(.year, from: date)
            for y in start...(start + 1) {
                let a = y % 19, b = y / 100, c = y % 100, d = b / 4, e = b % 4
                let f = (b + 8) / 25, g = (b - f + 1) / 3, h = (19 * a + b - d - g + 15) % 30
                let i = c / 4, k = c % 4, l = (32 + 2 * e + 2 * i - h - k) % 7, m = (a + 11 * h + 22 * l) / 451
                let month = (h + l - 7 * m + 114) / 31, day = (h + l - 7 * m + 114) % 31 + 1
                if let e = valid(y, month, day), e >= calendar.startOfDay(for: date) { return e }
            }
            return nil
        }
    }

    /// One day, for callers outside parsing.
    static func day(_ raw: String, now: Date, calendar: Calendar) -> Date? {
        Context(now: now, calendar: calendar).day(numbersForWords(raw.lowercased()))
    }

    // MARK: - Formatting

    /// "Sat, 24 Oct 2026" (with the time when it matters).
    static func format(_ date: Date, withTime: Bool, locale: Locale = .current) -> String {
        let f = DateFormatter()
        f.locale = locale
        f.setLocalizedDateFormatFromTemplate(withTime ? "EEEdMMMyjmm" : "EEEdMMMy")
        return f.string(from: date)
    }

    /// "24 Oct", or "24 Oct 2027" outside the current year.
    static func short(_ date: Date, now: Date, locale: Locale = .current, calendar: Calendar = .current) -> String {
        let f = DateFormatter()
        f.locale = locale
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        f.setLocalizedDateFormatFromTemplate(sameYear ? "dMMM" : "dMMMy")
        return f.string(from: date)
    }

    /// "in 5 days", "3 days ago", "today"; with a time within a day, "in 3 h 20 min".
    static func relative(_ date: Date, now: Date, withTime: Bool = false, calendar: Calendar = .current) -> String {
        if withTime, abs(date.timeIntervalSince(now)) < 86_400 {
            let minutes = Int((date.timeIntervalSince(now) / 60).rounded())
            if minutes == 0 { return "now" }
            let h = abs(minutes) / 60, m = abs(minutes) % 60
            let text = [h > 0 ? "\(h) h" : nil, m > 0 ? "\(m) min" : nil].compactMap(\.self).joined(separator: " ")
            return minutes > 0 ? "in \(text)" : "\(text) ago"
        }
        let d = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        switch d {
        case 0: return "today"
        case 1: return "tomorrow"
        case -1: return "yesterday"
        case let n where n > 0: return "in \(n) days"
        default: return "\(-d) days ago"
        }
    }

    /// "61 days" → "8 weeks 5 days".
    static func weeksAndDays(_ days: Int) -> String {
        let n = abs(days)
        guard n >= 7 else { return n == 1 ? "1 day" : "\(n) days" }
        let w = n / 7, r = n % 7
        return "\(w) week\(w == 1 ? "" : "s")" + (r > 0 ? " \(r) day\(r == 1 ? "" : "s")" : "")
    }

    /// Whole `unit`s between two moments, and the rest: (8, "8 weeks 5 days"), (2, "2 months 3 days").
    static func count(from: Date, to: Date, unit: Calendar.Component, calendar: Calendar = .current) -> (Int, String) {
        func plural(_ n: Int, _ word: String) -> String { "\(n) \(word)\(abs(n) == 1 ? "" : "s")" }
        switch unit {
        case .hour, .minute:
            let minutes = Int((to.timeIntervalSince(from) / 60).rounded(.towardZero))
            let h = abs(minutes) / 60, m = abs(minutes) % 60
            let text = [h > 0 ? plural(h, "hour") : nil, m > 0 || h == 0 ? plural(m, "minute") : nil].compactMap(\.self).joined(separator: " ")
            return (unit == .hour ? minutes / 60 : minutes, text)
        case .weekOfYear:
            let d = calendar.dateComponents([.day], from: calendar.startOfDay(for: from), to: calendar.startOfDay(for: to)).day ?? 0
            return (d / 7, weeksAndDays(d))
        default:
            let c = calendar.dateComponents([.year, .month, .day], from: calendar.startOfDay(for: from), to: calendar.startOfDay(for: to))
            let y = abs(c.year ?? 0), mo = abs(c.month ?? 0), d = abs(c.day ?? 0)
            let parts = [y > 0 ? plural(y, "year") : nil, mo > 0 ? plural(mo, "month") : nil, d > 0 ? plural(d, "day") : nil].compactMap(\.self)
            let total = unit == .year ? (c.year ?? 0) : (c.year ?? 0) * 12 + (c.month ?? 0)
            return (total, parts.isEmpty ? "0 days" : parts.joined(separator: " "))
        }
    }
}
