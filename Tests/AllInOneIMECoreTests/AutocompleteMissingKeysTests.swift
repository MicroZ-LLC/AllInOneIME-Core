import Foundation
import Testing

@testable import AllInOneIMECore

@Suite struct AutocompleteMissingKeysTests {
    @Test(arguments: [
        ("Sounds good, see you", "The total is 12*3=", Autocomplete.Typed.Reading.anotherText), ("total--3+5=8 and", "total—3+5=", .showsNothing),
        ("ab", "3+5=", .showsNothing),
    ])
    func aTextUnlikeWhatWasTypedIsAnotherOneOnlyAfterManyKeys(typed: String, told: String, reading: Autocomplete.Typed.Reading) {
        #expect(Autocomplete.Typed(typed).reading(of: told) { _ in nil } == reading)
    }

    @Test func theKeysAddedToALateTextNeverChangeItsAnswer() {
        let now = Date(timeIntervalSince1970: 1_766_448_000), utc = TimeZone(secondsFromGMT: 0) ?? .current
        let setting = InlineAnswer.Setting(now: now, timeZone: utc, region: "US", interfaceLanguage: "en", writesChinese: false)
        func answer(_ text: String) -> String? { InlineAnswer.found(before: text, after: "", in: setting)?.answer.text }
        for before in ["", "total ", "1+", "2", "5+1", "3+5=", "15% of ", "15% of 23", "15% of 1000", "we walked ", "9am to 1", "11", "ran 3 miles"] {
            for typed in [
                "1+2=", "2+2=", "11+1=", "1=", "3", "000", "000000", "ab", " or", "5 miles", "15% of 230", "15% of 23000000", "1+1234512345=", "=", "s",
                "1234512345=", "9am to 11am", "1am", "and 5 miles or so ", "3+5=8 and ",
            ] {
                for late in 0...min(8, typed.count) {
                    let told = before + typed.dropLast(late)
                    guard case let .sure(text) = Autocomplete.Typed(typed).reading(of: told, answer: answer) else { continue }
                    #expect(answer(text) == answer(before + typed), "\(told) for \(before + typed)")
                }
            }
        }
    }
}
