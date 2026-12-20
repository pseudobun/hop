import Foundation
import Testing
@testable import hop

struct NumberAnswerTests {
    static let posix = Locale(identifier: "en_US_POSIX")

    static func shown(_ q: String) -> String? {
        NumberAnswers.answer(q, locale: posix).map { $0.display ?? $0.result }
    }

    @Test(arguments: [
        // Bases
        ("255 in hex", "0xFF"), ("0xff", "255"), ("0b1010", "10"), ("0xff to bin", "0b11111111"), ("10 to binary", "0b1010"),
        ("0o17 in dec", "15"), ("0x1_000 in dec", "4096"), ("-255 in hex", "-0xFF"),
        // Roman numerals
        ("2026 in roman", "MMXXVI"), ("roman mmxxvi", "2026"), ("xiv to decimal", "14"), ("3999 in roman", "MMMCMXCIX"),
        // Percentages
        ("20 is what % of 80", "25 %"), ("what % of 80 is 20", "25 %"), ("20 of 80 in %", "25 %"), ("koliko % je 20 od 80", "25 %"),
        ("20/80 in %", "25 %"), ("% change from 80 to 100", "+25 %"), ("from 100 to 80 in %", "-20 %"), ("sprememba od 80 do 100", "+25 %"),
        ("25 is 20% of what", "125"), ("1,5 of 6 in %", "25 %"),
        // VAT
        ("100 € + ddv", "122.00 €"), ("100 € z ddv", "122.00 €"), ("122 € brez ddv", "100.00 €"), ("ddv od 100", "22.00"),
        ("vat of 100 €", "22.00 €"), ("100 + 9,5 % ddv", "109.50"), ("100 eur with vat 20%", "120.00 EUR"), ("ddv v 122 €", "22.00 €"),
        ("122 - ddv", "100.00"), ("2 * 50 € + ddv", "122.00 €"),
    ])
    func answers(_ query: String, _ expected: String) {
        #expect(Self.shown(query) == expected)
    }

    @Test(arguments: ["255", "24 in dec", "hello", "2 + 2", "mix", "iiii in decimal", "roman hello", "100 ddv", "0xzz", "4000 in roman",
                      "5 km in mi", "december"])
    func leavesOthersAlone(_ q: String) {
        #expect(NumberAnswers.answer(q, locale: Self.posix) == nil)
    }

    @Test func throughAnswers() {
        #expect(Answers.answer(for: "255 in hex", config: HopConfig(), isAmbiguous: false)?.result == "0xFF")
        #expect(Answers.answer(for: "100 € z ddv", config: HopConfig(), isAmbiguous: false)?.display?.hasSuffix(" €") == true)
        #expect(Answers.answer(for: "24 in dec", config: HopConfig(), isAmbiguous: false)?.kind != "Number")
    }
}
