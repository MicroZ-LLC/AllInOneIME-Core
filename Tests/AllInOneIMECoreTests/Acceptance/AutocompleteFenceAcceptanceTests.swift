import Testing
@testable import AllInOneIMECore

@Suite struct AutocompleteFenceAcceptanceTests {
    static let before = "Can we push the deadline to"
    static let answers = [
        "```text\n next Wednesday?\n```",
        "```\n next Wednesday?\n```",
        "```plaintext\n next Wednesday?\n```",
        "```text\r\n next Wednesday?\r\n```",
        "```text\n next Wednesday?",
    ]

    @Test(arguments: answers)
    func theFenceLineAndItsLanguageAreNotTheSuggestion(_ answer: String) {
        #expect(Autocomplete.trimmed(answer, before: Self.before) == " next Wednesday?")
    }

    @Test(arguments: answers)
    func theStreamIsNotStoppedBeforeTheSuggestionCame(_ answer: String) {
        for end in answer.unicodeScalars.indices {
            let prefix = String(answer.unicodeScalars[..<end])
            guard Autocomplete.isEnough(prefix) else { continue }
            #expect(Autocomplete.trimmed(prefix, before: Self.before) == " next Wednesday?", "\(prefix.debugDescription)")
        }
    }
}
