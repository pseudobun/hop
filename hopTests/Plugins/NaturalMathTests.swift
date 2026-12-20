import Foundation
import Testing
@testable import hop

struct NaturalMathTests {
    static func shown(_ q: String) -> String? {
        Answers.answer(for: q, config: HopConfig(), isAmbiguous: false).map { $0.display ?? $0.result }
    }

    static func number(_ s: String) -> String { Calculator.format(Decimal(string: s)!) }

    @Test(arguments: [
        ("20% of 100", "20"), ("20 % od 100", "20"), ("20 percent of 100", "20"), ("20 procentov od 100", "20"),
        ("what is 20% of 100", "20"), ("koliko je 20% od 100", "20"), ("20% off 100", "80"), ("20% popust na 100", "80"),
        ("15% tip on 80", "92"), ("20% more than 100", "120"), ("20% less than 100", "80"), ("half of 100", "50"),
        ("polovica od 100", "50"), ("1/3 of 90", "30"), ("a quarter of 200", "50"), ("100 * 20%", "20"), ("5 times 3", "15"),
        ("12 deljeno s 4", "3"), ("square root of 16", "4"), ("2+2=", "4"), ("what is 2 + 2", "4"), ("15% of 80 + 5", "17"),
    ])
    func plainNumbers(_ query: String, _ expected: String) {
        #expect(Self.shown(query) == Self.number(expected))
    }

    @Test func money() {
        #expect(Self.shown("20% off 100 €")?.hasSuffix(" €") == true)
        #expect(Self.shown("20% of 100 €")?.hasSuffix(" €") == true)
    }

    @Test(arguments: ["2 of 3", "safari", "of 100", "20% of", "half"])
    func notMath(_ q: String) {
        #expect(Answers.answer(for: q, config: HopConfig(), isAmbiguous: false)?.kind != "Calculator")
    }
}
