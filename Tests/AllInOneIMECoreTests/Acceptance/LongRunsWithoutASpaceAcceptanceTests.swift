import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct LongRunsWithoutASpaceAcceptanceTests {
    struct Run: Sendable, CustomTestStringConvertible {
        let name: String
        let part: String

        var testDescription: String { name }
        var text: String { String(String(repeating: part, count: 90_000 / part.count + 1).prefix(90_000)) }
    }

    static let named = [
        Run(name: "letters that are no word", part: "xkqzvbnmtrwplkjhgfds"), Run(name: "English words", part: "notificationsettings"),
        Run(name: "letters and digits", part: "a1b2c3d4e5f6g7h8"), Run(name: "aB3/", part: "aB3/"), Run(name: "a-", part: "a-"),
        Run(name: "hexadecimal digits", part: "0123456789abcdef"),
    ]
    static let others = [
        Run(name: "one letter", part: "a"), Run(name: "capitals", part: "XKQZVBNMTRWPLKJHGFDS"),
        Run(name: "hexadecimal digits that begin with a letter", part: "deadbeef42"), Run(name: "Chinese characters", part: "明天开会"),
    ]

    static func hide(_ text: String) throws -> (sent: String, redaction: Redaction, time: Duration) {
        var redaction = try #require(Redaction(RedactionSettings(enabled: true)))
        var sent = ""
        let time = Timing.cpuTime { sent = redaction.hide(PromptText(text)) }
        return (sent, redaction, time)
    }

    static func expectInTwoSeconds(_ text: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        var times: [Duration] = []
        while times.count < 3, times.allSatisfy({ $0 >= .seconds(2) && $0 < .seconds(6) }) {
            let (sent, redaction, time) = try hide(text)
            times.append(time)
            #expect(redaction.restore(sent) == text, sourceLocation: sourceLocation)
        }
        #expect(times.contains { $0 < .seconds(2) }, "\(times)", sourceLocation: sourceLocation)
    }

    @Test(arguments: named + others)
    func ninetyThousandCharactersAreCheckedInTwoSeconds(_ run: Run) throws {
        #expect(run.text.count == 90_000 && !run.text.contains(" "), "the premise")
        try Self.expectInTwoSeconds(run.text)
    }

    @Test(arguments: named)
    func ninetyThousandCharactersInsideAMessageAreCheckedInTwoSeconds(_ run: Run) throws {
        try Self.expectInTwoSeconds("Ann: look at this " + run.text + " and tell me")
    }

    @Test(arguments: ["xkqzvbnmtrwplkjhgfdsxkqzvbnmtrwplkjhgfds", "qwrtpsdfghjklzxcvbnmmnbvcxzlkjhgfdsptrwq", "bcdfghjklmnpqrstvwxzbcdfghjklmnpqrstvwxz"])
    func fortyLettersThatAreNoWordAreHiddenAsAKey(_ key: String) throws {
        #expect(key.count == 40, "the premise")
        for (before, after) in [("", ""), ("the key is ", ""), ("the key is ", " thanks"), ("Ann: ", "\nBob: ok")] {
            let (sent, redaction, _) = try Self.hide(before + key + after)
            #expect(sent == before + "[KEY_1]" + after, "\(sent)")
            #expect(redaction.hidden.map(\.value) == [key] && redaction.hidden.map(\.kind) == [.key], "\(redaction.hidden)")
            #expect(redaction.restore(sent) == before + key + after)
        }
    }

    @Test(arguments: ["internationalization", "notificationsettings", "backgroundprocesses", "characteristically"])
    func anEnglishWordOrTwoRunTogetherAreNotHidden(_ word: String) throws {
        for (before, after) in [("", ""), ("the word is ", ""), ("the word is ", " thanks"), ("Ann: ", "\nBob: ok")] {
            let (sent, redaction, _) = try Self.hide(before + word + after)
            #expect(sent == before + word + after && redaction.hidden.isEmpty, "\(sent)")
        }
    }
}
