import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(FrontContextOn())
struct AutocompleteRepairBrokenKeyAcceptanceTests {
    struct Key: Sendable, CustomTestStringConvertible {
        let prefix, rest: String
        var whole: String { prefix + rest }
        var testDescription: String { prefix }

        var cuts: [Int] { [prefix.count, prefix.count + 3, whole.count / 2, whole.count - 6, whole.count - 4] }

        func broken(at cut: Int, by separator: String) -> String { whole.prefix(cut) + separator + whole.dropFirst(cut) }
        func parts(at cut: Int) -> [String] { [String(whole.prefix(cut)), String(whole.dropFirst(cut))] }
    }

    static let letters = "q7Rt2mZx9LbV4nKp8WcY3sDf6HjG5vTa1QeU0iMo"
    static let keys = [
        Key(prefix: "ghp_", rest: String(letters.prefix(36))),
        Key(prefix: "sk_live_", rest: String(letters.prefix(24))),
        Key(prefix: "sk-", rest: String(letters.prefix(27))),
        Key(prefix: "AKIA", rest: String(letters.uppercased().prefix(16))),
        Key(prefix: "xoxb-", rest: "2718281828-3141592653-" + letters.prefix(24)),
        Key(prefix: "AIza", rest: String(letters.prefix(35))),
    ]
    static let separators = ["\n", "\r\n", " ", "  ", "\t"]

    static func redaction() -> Redaction { Redaction(RedactionSettings(enabled: true))! }

    @Test(arguments: keys, separators)
    func r3_aBrokenKeyInATextIsHiddenWhole(_ key: Key, by separator: String) {
        for cut in key.cuts {
            for (before, after) in [("The token is ", " for now"), ("", ""), ("给你：", "。"), ("(", ")")] {
                let text = before + key.broken(at: cut, by: separator) + after
                var redaction = Self.redaction()
                let hidden = redaction.hide(text)
                #expect(hidden == before + "[KEY_1]" + after, "cut at \(cut)")
                #expect(redaction.restore(hidden) == text, "cut at \(cut)")
            }
        }
    }

    @Test(arguments: keys)
    func r3_atEveryPlaceItIsCutNothingOfItStays(_ key: Key) {
        for cut in key.prefix.count...(key.whole.count - 4) {
            var redaction = Self.redaction()
            let hidden = redaction.hide("The token is \(key.broken(at: cut, by: " ")) for now")
            #expect(hidden == "The token is [KEY_1] for now", "cut at \(cut)")
        }
    }

    @Test(arguments: keys, separators)
    func r3_aBrokenKeyInAMessageDoesNotGo(_ key: Key, by separator: String) async {
        for cut in key.cuts {
            let sent = await AutocompleteChatHiddenAcceptanceTests.sent(["The token is \(key.broken(at: cut, by: separator)) for now", "Thanks"])
            #expect(sent.conversation == ["<them>The token is [KEY_1] for now</them>", "<them>Thanks</them>"], "cut at \(cut)")
            #expect(!ESScan.holds(sent.body, key.whole), "cut at \(cut)")
        }
    }

    @Test(arguments: keys, separators)
    func r3_aBrokenKeyInTheDraftDoesNotGo(_ key: Key, by separator: String) async {
        for cut in key.cuts {
            for texts in [[], ["Which token?"]] {
                let sent = await AutocompleteChatHiddenAcceptanceTests.sent(texts, draft: "It is \(key.broken(at: cut, by: separator)) and")
                #expect(sent.user.hasSuffix("<before>It is [KEY_1] and</before>"), "cut at \(cut)")
                #expect(!ESScan.holds(sent.body, key.whole), "cut at \(cut)")
            }
        }
    }

    @Test(arguments: keys, [" ", "\n"])
    func r3_aBrokenKeyBehindAWholeOneIsHiddenToo(_ key: Key, by separator: String) {
        var readable: [String] = []
        for cut in key.cuts {
            for first in Self.keys {
                let text = "\(first.whole) \(key.broken(at: cut, by: separator)) are the two"
                var redaction = Self.redaction()
                let hidden = redaction.hide(text)
                if hidden.contains(first.rest.suffix(12)) || hidden.contains(key.parts(at: cut)[1]) { readable.append(hidden) }
                #expect(hidden.hasSuffix(" are the two") && redaction.restore(hidden) == text)
            }
        }
        #expect(readable.isEmpty, "\(readable.count) of \(key.cuts.count * Self.keys.count) texts")
    }

    static let ordinary = [
        "sk- and then", "ghp_ is how it starts", "sk- configuration of the server", "sk- internationalization matters",
        "sk_live_ keys are for the real shop", "AKIA stands before the letters", "xoxb- tokens are for bots",
        "AIza begins every one of them", "gho_ and ghp_ differ", "hf_ comes from Hugging Face", "sk- 和别的字",
    ]

    @Test(arguments: ordinary, separators)
    func r3_aBeginningBeforeOrdinaryWordsStays(_ text: String, by separator: String) {
        let words = text.components(separatedBy: " ")
        let broken = words[0] + separator + words.dropFirst().joined(separator: " ")
        for text: String in [broken, "It starts with " + broken + "."] {
            var redaction = Self.redaction()
            #expect(redaction.hide(text) == text)
        }
    }

    @Test(arguments: keys, separators)
    func r3_theWordsAfterAWholeKeyStay(_ key: Key, by separator: String) {
        for words in ["please check", "is the token", "GitHub made it", "YouTube needs it", "OK", "internationalization uses it", "请看一下"] {
            let text = "Here: " + key.whole + separator + words
            var redaction = Self.redaction()
            let hidden = redaction.hide(text)
            #expect(hidden == "Here: [KEY_1]" + separator + words)
            #expect(redaction.restore(hidden) == text)
        }
    }

    @Test func r3_longOrdinaryTextWithManyBeginningsTakesLessThanASecond() {
        let beginnings = Self.keys.map(\.prefix)
        let filler = "and then we talk about the plan for the week with everybody here "
        var text = ""
        for index in 0..<500 {
            let piece = beginnings[index % beginnings.count] + " " + String(repeating: filler, count: 4)
            text += piece.prefix(199) + " "
        }
        #expect(text.count == 100_000)
        let clock = ContinuousClock()
        let fastest = (0..<3).map { _ in
            clock.measure {
                var redaction = Self.redaction()
                #expect(redaction.hide(text) == text)
            }
        }.min()
        #expect((fastest ?? .seconds(9)) < .seconds(1))
    }
}
