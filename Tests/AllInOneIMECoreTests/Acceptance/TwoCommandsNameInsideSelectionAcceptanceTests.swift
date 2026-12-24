import AllInOneIMETestSupport
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct TwoCommandsNameInsideSelectionAcceptanceTests {
    typealias Rig = TwoCommandsRig

    static let texts = [
        "可以用@translate 来翻译网页。",
        "1. open the page\n@translate hello\n3. close it",
        "@translate hello",
        "Type @translate to translate the page.",
        "可以用@translate",
    ]

    static func asked(_ text: String, pair: TwoCommands = .improveTranslate, answering versions: [String] = Rig.versions,
                      sourceLocation: SourceLocation = #_sourceLocation) throws -> Rig {
        let rig = Rig(pair)
        rig.select(text)
        rig.open(pair.opening)
        try rig.act(answering: versions)
        #expect(rig.rig.requests == 1, "\(rig.rig.requests) requests", sourceLocation: sourceLocation)
        let sent = try rig.sent()
        rig.expectOnlyTheFirst(sent, about: text, sourceLocation: sourceLocation)
        #expect(!sent.system.contains("Target language"), "\(text): \(sent.system)", sourceLocation: sourceLocation)
        return rig
    }

    @Test(arguments: texts)
    func improveWithoutWordsOnlyImprovesASelectedTextThatNamesTheOtherCommand(_ text: String) async throws {
        try await withInterfaceLanguage("en") {
            let rig = try Self.asked(text)
            #expect(rig.host.panel?.rows.contains { $0.text == text } == true || text.contains("\n"), "\(rig.listed)")
            rig.type("shorter")
            try rig.act(answering: ["Shorter."])
            let second = try rig.sent(1)
            #expect(second.messages.first?.text == text && second.system.contains(PresetCommand.improve.defaultPrompt(language: "en")), "\(second.messages)")
            #expect(!second.system.contains(PresetCommand.translate.defaultPrompt(language: "en")), "\(second.system)")
        }
    }

    @Test(arguments: texts)
    func translateWithoutWordsOnlyTranslatesASelectedTextThatNamesTheOtherCommand(_ text: String) async throws {
        try await withInterfaceLanguage("en") {
            let pair = TwoCommands(trigger: "@", leads: .translate, names: .standard), other = text.replacingOccurrences(of: "@translate", with: "@improve")
            let rig = Rig(pair)
            rig.select(other)
            rig.open(pair.opening)
            try rig.act()
            rig.expectOnlyTheFirst(try rig.sent(), about: other)
        }
    }

    @Test(arguments: texts)
    func bothNamesTypedStillDoBothWithSuchAText(_ text: String) async throws {
        try await withInterfaceLanguage("en") {
            let pair = TwoCommands.improveTranslate, rig = Rig(pair)
            rig.select(text)
            rig.open(pair.written + " ")
            try rig.act()
            let sent = try rig.sent()
            #expect(rig.rig.requests == 1 && sent.lastUser == text, "\(sent.messages)")
            #expect(PresetCommand.allCases.allSatisfy { sent.system.contains($0.defaultPrompt(language: "en")) }, "\(sent.system)")
        }
    }
}
