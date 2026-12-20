import Foundation
import Testing
@testable import hop

struct DateMathMoreTests {
    static let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Ljubljana")!
        c.firstWeekday = 2
        c.minimumDaysInFirstWeek = 4
        return c
    }()
    static let now = cal.date(from: DateComponents(year: 2026, month: 10, day: 24, hour: 10))! // a Saturday

    static func parse(_ q: String) -> DateMath.Answer? { DateMath.parse(q, now: now, calendar: cal) }

    /// "2026-10-27", or "2026-10-25 15:00" when the time matters.
    static func text(_ q: String) -> String? {
        guard case .date(let d, let withTime) = parse(q) else { return nil }
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute], from: d)
        let day = String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
        return withTime ? day + String(format: " %02d:%02d", c.hour!, c.minute!) : day
    }

    @Test(arguments: [
        // Words for numbers, typos
        ("three days from now", "2026-10-27"), ("three dasy from now", "2026-10-27"), ("a week from now", "2026-10-31"),
        ("in a week", "2026-10-31"), ("two weeks ago", "2026-10-10"), ("twenty-one days from now", "2026-11-14"),
        ("a couple of days ago", "2026-10-22"), ("čez tri dni", "2026-10-27"), ("v 3 dneh", "2026-10-27"),
        ("pred dvema tednoma", "2026-10-10"), ("tommorow", "2026-10-25"), ("nxet friday", "2026-10-30"),
        // Named days
        ("day after tomorrow", "2026-10-26"), ("pojutrišnjem", "2026-10-26"), ("day before yesterday", "2026-10-22"),
        ("v petek", "2026-10-30"), ("on monday", "2026-10-26"), ("coming friday", "2026-10-30"),
        ("easter", "2027-03-28"), ("easter monday", "2027-03-29"), ("good friday", "2027-03-26"), ("dan državnosti", "2027-06-25"),
        ("the 15th", "2026-11-15"), ("march 15th", "2027-03-15"), ("15th of march", "2027-03-15"), ("15. marca", "2027-03-15"),
        ("24. 12. 2026", "2026-12-24"), ("what day is 24.12.2026", "2026-12-24"),
        // Periods
        ("next week", "2026-10-31"), ("next month", "2026-11-24"), ("last year", "2025-10-24"), ("naslednji teden", "2026-10-31"),
        ("prihodnje leto", "2027-10-24"), ("this weekend", "2026-10-24"), ("next weekend", "2026-10-31"),
        ("end of month", "2026-10-31"), ("konec meseca", "2026-10-31"), ("start of next month", "2026-11-01"),
        ("end of the year", "2026-12-31"), ("end of next week", "2026-11-01"), ("end of quarter", "2026-12-31"),
        ("začetek naslednjega leta", "2027-01-01"), ("start of last month", "2026-09-01"),
        // Compound and business durations
        ("today + 1 week 2 days", "2026-11-02"), ("in 2 weeks and 3 days", "2026-11-10"), ("čez 2 tedna in 3 dni", "2026-11-10"),
        ("in 1 week, 2 days", "2026-11-02"), ("3 working days from now", "2026-10-28"), ("čez 3 delovne dni", "2026-10-28"),
        ("in 5 business days", "2026-10-30"), ("tomorrow + 2 weeks", "2026-11-08"), ("2026-12-24 - 1 week", "2026-12-17"),
        ("3 days before christmas", "2026-12-22"), ("2 weeks after 1.3.", "2027-03-15"), ("1 month after next friday", "2026-11-30"),
        ("in 0.5 days", "2026-10-24 22:00"), ("in 1.5 days", "2026-10-25 21:00"), ("in 3days", "2026-10-27"),
        // Times
        ("tomorrow at 15:00", "2026-10-25 15:00"), ("jutri ob 9", "2026-10-25 09:00"), ("in 3 days at 9am", "2026-10-27 09:00"),
        ("friday 17:30", "2026-10-30 17:30"), ("next monday at noon", "2026-10-26 12:00"), ("in 2 hours", "2026-10-24 12:00"),
        ("in 1,5 h", "2026-10-24 11:30"), ("half an hour from now", "2026-10-24 10:30"), ("pol ure od zdaj", "2026-10-24 10:30"),
        ("tomorrow at 9 + 90 min", "2026-10-25 10:30"), ("at 17:00", "2026-10-24 17:00"),
        // Unix
        ("1767225600", "2026-01-01 01:00"), ("1767225600000", "2026-01-01 01:00"), ("@1767225600", "2026-01-01 01:00"),
    ])
    func dates(_ query: String, _ expected: String) {
        #expect(Self.text(query) == expected)
    }

    @Test func countsBetween() {
        #expect(Self.parse("koliko dni do božiča").flatMap { if case .days(let n, _, _) = $0 { n } else { nil } } == 62)
        #expect(Self.parse("from today to christmas").flatMap { if case .days(let n, _, _) = $0 { n } else { nil } } == 62)
        #expect(Self.parse("how many days until christmas").flatMap { if case .days(let n, _, _) = $0 { n } else { nil } } == 62)
        guard case .between(let from, let to, let unit)? = Self.parse("weeks until christmas") else { Issue.record("weeks"); return }
        #expect(unit == .weekOfYear && DateMath.count(from: from, to: to, unit: unit, calendar: Self.cal) == (8, "8 weeks 6 days"))
        guard case .between(let f2, let t2, let u2)? = Self.parse("months since 1.1.2020") else { Issue.record("months"); return }
        #expect(DateMath.count(from: f2, to: t2, unit: u2, calendar: Self.cal) == (81, "6 years 9 months 23 days"))
        guard case .between(let f3, let t3, let u3)? = Self.parse("hours until tomorrow at 15:00") else { Issue.record("hours"); return }
        #expect(DateMath.count(from: f3, to: t3, unit: u3, calendar: Self.cal) == (30, "30 hours"))
        guard case .between(_, _, let u4)? = Self.parse("years since 12.5.1998") else { Issue.record("years"); return }
        #expect(u4 == .year)
    }

    @Test func weeksDaysAndUnixTime() {
        #expect(Self.parse("week of 24.12.2026") == .week(52, year: 2026, of: Self.cal.date(from: DateComponents(year: 2026, month: 12, day: 24))!))
        #expect(Self.parse("week number") == .week(43, year: 2026))
        #expect(Self.parse("day of year") == .dayOfYear(297, of: Self.cal.startOfDay(for: Self.now)))
        #expect(Self.parse("unix time") == .unix(Int(Self.now.timeIntervalSince1970), of: Self.now))
        let tomorrow = Self.cal.date(from: DateComponents(year: 2026, month: 10, day: 25))!
        #expect(Self.parse("tomorrow in unix") == .unix(Int(tomorrow.timeIntervalSince1970), of: tomorrow))
    }

    @Test(arguments: ["12", "2+2", "safari", "5 km", "monday.com", "1.5", "pet", "1234", "a", "in 5", "next", "31.2.2026",
                      "12345678901", "hello world", "weak", "mont", "visual studio code", "3 days", "petek.si"])
    func leavesOtherQueriesAlone(_ q: String) {
        #expect(Self.parse(q) == nil)
    }

    @Test(arguments: [("dasy", "days"), ("tommorow", "tomorrow"), ("nxet", "next"), ("safari", "safari"), ("days", "days")])
    func typos(_ word: String, _ expected: String) {
        #expect(DateMath.correctingTypos(word) == expected)
    }

    @Test func answersAreDates() {
        for q in ["tomorrow at 15:00", "three days from now", "in 2 hours", "half an hour from now", "next week", "end of month",
                  "weeks until christmas", "1767225600", "unix time", "day of year", "in 2 weeks and 3 days"] {
            #expect(Answers.answer(for: q, config: HopConfig(), isAmbiguous: false)?.kind == "Date", "\(q)")
        }
    }
}
