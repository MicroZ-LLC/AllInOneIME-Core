import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct CleanPasteBracketWorkReviewAcceptanceTests {
    private func fastest(_ text: String) -> Duration {
        let clock = ContinuousClock()
        let runs = (0..<3).map { _ in clock.measure { _ = PasteCleaning.cleaned(text) } }
        return runs.min() ?? .zero
    }

    @Test func fiveTimesTheBracketsIsAboutFiveTimesTheWork() {
        let few = fastest(String(repeating: "[", count: 20_000))
        let many = fastest(String(repeating: "[", count: 100_000))
        #expect(many < few * 15, "20,000: \(few), 100,000: \(many)")
    }

    @Test func openBracketsCostAboutWhatOtherMarksCost() {
        let marks = fastest(String(repeating: "a*", count: 10_000))
        let brackets = fastest(String(repeating: "[", count: 20_000))
        #expect(brackets < marks * 20, "20,000 characters with * marks: \(marks), 20,000 [: \(brackets)")
    }

    @Test func aLinkAfterManyOpenBracketsIsStillCleaned() {
        let brackets = String(repeating: "[", count: 5_000)
        let cleaned = PasteCleaning.cleaned(brackets + " [doc](https://x.com/?utm_source=a)")
        #expect(cleaned?.text == brackets + " doc (https://x.com/)")
    }
}
