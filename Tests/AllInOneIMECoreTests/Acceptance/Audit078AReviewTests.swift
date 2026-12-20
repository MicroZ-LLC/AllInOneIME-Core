import Foundation
import Testing
@testable import AllInOneIMECore

struct Audit078AReviewTests {

    static func config(_ json: String) throws -> Config {
        try JSONDecoder().decode(Config.self, from: Data(json.utf8))
    }

    static func fittedFollowUp(_ config: Config) -> (request: ConverseRequest, shortened: Bool) {
        let rounds = [QuestionChat.Round(question: "What is a monad?", answer: "A way to chain computations."),
                      QuestionChat.Round(question: "An example?", answer: "Optional chaining in Swift.")]
        let request = QuestionChat.request(rounds, question: "And in Haskell?", config: config)
        let model = config.settings(for: config.provider)
        return QuestionChat.fit(request, provider: config.provider, model: model.model ?? config.modelId, baseURL: model.baseURL,
                                appleContextSize: 0, maxTokens: request.inferenceConfig.maxTokens ?? config.maxTokens)
    }

    @Test(arguments: ["anthropic", "openai"], ["-9223372036854775808", "-9223372036854775000"])
    func aMaxTokensNearIntMinDoesntCrashAFollowUpQuestion(_ provider: String, _ maxTokens: String) async {
        await #expect(processExitsWith: .success, "a \(provider) follow-up with \"maxTokens\": \(maxTokens)") { [provider, maxTokens] in
            let config = try Self.config(#"{"provider": "\#(provider)", "maxTokens": \#(maxTokens)}"#)
            let fitted = Self.fittedFollowUp(config)
            let last = fitted.request.messages.last.map { $0.content.map(\.text).joined() }
            exit(last?.contains("And in Haskell?") == true ? EXIT_SUCCESS : EXIT_FAILURE)
        }
    }

    @Test func aMaxTokensOfIntMinIsReadBoundedAndStillOutOfRange() throws {
        let json = #"{"provider": "anthropic", "maxTokens": -9223372036854775808}"#
        let config = try Self.config(json)
        #expect(config.maxTokens < 1, "still out of range: \(config.maxTokens)")
        #expect(config.maxTokens >= Int(Int32.min), "not below Int32.min: \(config.maxTokens)")
        let findings = Doctor.configFindings(data: Data(json.utf8), error: nil, config: config, language: "en")
        #expect(findings.contains { $0.status == .problem && $0.title.contains("out of range") }, "\(findings.map(\.title))")
    }

    @Test func anOrdinaryMaxTokensIsReadUnchanged() throws {
        let json = #"{"provider": "anthropic", "maxTokens": 4096}"#
        let config = try Self.config(json)
        #expect(config.maxTokens == 4096)
        let findings = Doctor.configFindings(data: Data(json.utf8), error: nil, config: config, language: "en")
        #expect(!findings.contains { $0.title.contains("out of range") }, "\(findings.map(\.title))")
        let fitted = Self.fittedFollowUp(config)
        #expect(!fitted.shortened && fitted.request.messages.count == 5)
    }

    struct Told: Sendable, CustomTestStringConvertible {
        let name: String
        let location: Int
        let selected: String
        let result: String
        var testDescription: String { name }

        init(_ name: String, _ location: Int, _ selected: String, _ result: String) {
            (self.name, self.location, self.selected, self.result) = (name, location, selected, result)
        }
    }

    static let nearIntMax: [Told] = [
        Told("a result longer than the room before Int.max", Int.max - 2, "x", "abc"),
        Told("a selection's text longer than the room before Int.max", Int.max - 1, "hello", "abc"),
    ]

    @Test(arguments: nearIntMax)
    func aSelectionNearIntMaxCantBeToldApart(_ told: Told) async {
        let (location, selected, result) = (told.location, told.selected, told.result)
        await #expect(processExitsWith: .success, "whether \(told.name) was taken") {
            [location = location as Int, selected = selected as String, result = result as String] in
            let selection = Composer.Selection(text: selected, range: location..<location + 1)
            let answer = SessionText.selectionNotReplaced(selection, by: result) { _ in selected }
            exit(answer == nil ? EXIT_SUCCESS : EXIT_FAILURE)
        }
    }

    @Test func aWellFormedFieldIsToldApartAsBefore() {
        let selection = Composer.Selection(text: "world", range: 6..<11)
        #expect(SessionText.selectionNotReplaced(selection, by: "there", read: Self.read("hello there")) == false, "taken")
        #expect(SessionText.selectionNotReplaced(selection, by: "there", read: Self.read("hello worldthere")) == true, "after it")
        #expect(SessionText.selectionNotReplaced(selection, by: "there", read: Self.read("hello world")) == true, "nothing went in")
        #expect(SessionText.selectionNotReplaced(selection, by: "there") { _ in nil } == nil, "the field doesn't say")
    }

    static func read(_ document: String) -> (Range<Int>) -> String? {
        { range in
            let text = document as NSString
            guard range.upperBound <= text.length else { return nil }
            return text.substring(with: NSRange(location: range.lowerBound, length: range.count))
        }
    }

    struct Mixed: Sendable, CustomTestStringConvertible {
        let name: String
        let selected: String
        let result: String
        var testDescription: String { name }

        init(_ name: String, _ selected: String, _ result: String) {
            (self.name, self.selected, self.result) = (name, selected, result)
        }
    }

    static let mixed: [Mixed] = [
        Mixed("an NFC selection, an NFD result", "caf\u{E9}", "cafe\u{301} au lait"),
        Mixed("an NFD selection, an NFC result", "cafe\u{301}", "caf\u{E9} au lait"),
        Mixed("NFC Hangul selected, NFD Hangul in the result", "한국", "한국어".decomposedStringWithCanonicalMapping),
        Mixed("NFD Hangul selected, NFC Hangul in the result", "한국".decomposedStringWithCanonicalMapping, "한국어"),
    ]

    @Test(arguments: mixed)
    func aResultThatStartsWithTheSelectionOnlyCanonicallyIsToldApart(_ pair: Mixed) throws {
        let (selected, result) = (pair.selected, pair.result)
        let selection = Composer.Selection(text: selected, range: 6..<6 + selected.utf16.count)
        try #require(result.hasPrefix(selected) && !result.utf16.starts(with: selected.utf16))
        try #require(SessionText.afterSelection(result, selection) == nil)
        let more = ", and then some more"
        #expect(SessionText.selectionNotReplaced(selection, by: result, read: Self.read("hello " + selected + more)) == true,
                "nothing went in")
        #expect(SessionText.selectionNotReplaced(selection, by: result, read: Self.read("hello " + selected + result + more)) == true,
                "the result went in after the selection")
        #expect(SessionText.selectionNotReplaced(selection, by: result, read: Self.read("hello " + result + more)) == false,
                "the result in the selection's place")
    }

    @Test func aResultThatStartsWithTheSelectionsVeryUnitsIsNotToldApart() {
        let more = ", and then some more"
        for selected in ["caf\u{E9}", "cafe\u{301}"] {
            let selection = Composer.Selection(text: selected, range: 6..<6 + selected.utf16.count)
            let result = selected + " au lait"
            #expect(SessionText.afterSelection(result, selection)?.text == " au lait")
            for document in ["hello " + selected + more, "hello " + selected + " au lait" + more] {
                #expect(SessionText.selectionNotReplaced(selection, by: result, read: Self.read(document)) == nil, "\(document)")
            }
            #expect(SessionText.selectionNotReplaced(selection, by: selected, read: Self.read("hello " + selected + more)) == nil,
                    "the same text")
        }
    }
}
