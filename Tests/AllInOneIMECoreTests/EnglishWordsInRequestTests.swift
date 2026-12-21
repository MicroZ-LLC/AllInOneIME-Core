import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct EnglishWordsInRequestTests {
    let left = KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}")
    let one = KeyEvent(keyCode: 0, characters: "1")

    func engine() -> FakeEngine {
        let engine = FakeEngine()
        engine.dictionary["summarize"] = ["summarize", "苏"]
        engine.dictionary["this"] = ["this", "体会"]
        engine.dictionary["hello"] = ["hello", "合理了"]
        return engine
    }

    func config() -> Config {
        var config = Config.default
        config.uiLanguage = "en"
        config.provider = .apple
        config.questionBackend = nil
        config.inputLanguages = [.chinese, .english]
        config.defaultInput = .chinese
        return config
    }

    func host() -> FakeHost {
        let fixed = config()
        let engine = engine()
        let converter = Converter(loadConfig: { fixed }, loadJargon: { _ in [] },
                                  appleModel: StubAppleModel(answer: ["OK"]))
        var services = SessionServices(converter: converter, loadSettings: { fixed })
        services.levelOne = { .engine(engine) }
        services.englishDictionary = { EnglishDictionary(["summarize", "this", "hello"]) }
        let host = FakeHost(services: services)
        host.focus()
        return host
    }

    func toChinese(_ host: FakeHost) throws {
        let shift = Key.modifier(.shift, .left)
        host.modifiers(ModifierChange(key: shift, modifiers: [.shift, .leftShift], timestamp: 100))
        host.modifiers(ModifierChange(key: shift, modifiers: [], timestamp: 100.1))
        try #require(host.composer.inputLanguage == .chinese)
    }

    func startQuestion(_ host: FakeHost) {
        host.composer.setInputMode(.english)
        host.type("@question")
        host.press(FakeHost.tab)
    }

    func request() throws -> FakeHost {
        let host = host()
        startQuestion(host)
        try toChinese(host)
        try #require(host.composer.draftCommand == .question)
        return host
    }

    func followUp() throws -> FakeHost {
        let host = host()
        startQuestion(host)
        host.type("what is rust")
        host.press(FakeHost.enter)
        try #require(host.settle(timeout: 5) { host.composer.canRefine && host.composer.chatRounds.first?.answer == "OK" })
        try toChinese(host)
        return host
    }

    func moveLeft(_ host: FakeHost, _ times: Int) {
        for _ in 0..<times { host.press(left) }
    }

    @Test func twoEnglishWordsInARequestKeepTheirSpace() async throws {
        try await withInterfaceLanguage("en") {
            let host = try request()
            host.type("summarize ")
            #expect(host.composer.draft == "@question summarize", "\(host.composer.draft)")
            host.type("this ")
            #expect(host.composer.draft == "@question summarize this", "\(host.composer.draft)")
        }
    }

    @Test func aWordPickedByDigitInARequestKeepsTheSpace() async throws {
        try await withInterfaceLanguage("en") {
            let host = try request()
            host.type("summarize ")
            host.type("this")
            host.press(one)
            #expect(host.composer.draft == "@question summarize this", "\(host.composer.draft)")
        }
    }

    @Test func noSpaceBetweenAnEnglishWordAndFollowingChinese() async throws {
        try await withInterfaceLanguage("en") {
            let host = try request()
            host.type("summarize nihao ")
            #expect(host.composer.draft == "@question summarize你好", "\(host.composer.draft)")
        }
    }

    @Test func noSpaceBetweenChineseAndAFollowingEnglishWord() async throws {
        try await withInterfaceLanguage("en") {
            let host = try request()
            host.type("nihao this ")
            #expect(host.composer.draft == "@question 你好this", "\(host.composer.draft)")
        }
    }

    @Test func theTextBeforeTheCaretGivesTheSpace() async throws {
        try await withInterfaceLanguage("en") {
            let host = try request()
            host.type("summarize nihao ")
            moveLeft(host, 2)
            host.type("this ")
            #expect(host.composer.draft == "@question summarize this你好", "\(host.composer.draft)")
        }
    }

    @Test func textAfterTheCaretGivesNoSpace() async throws {
        try await withInterfaceLanguage("en") {
            let host = try request()
            host.type("summarize ")
            moveLeft(host, "summarize".count)
            host.type("this ")
            #expect(host.composer.draft == "@question thissummarize", "\(host.composer.draft)")
        }
    }

    @Test func aDroppedRequestLeavesNoSpaceForTheNextWord() async throws {
        try await withInterfaceLanguage("en") {
            let host = try request()
            host.type("summarize ")
            host.press(FakeHost.escape)
            try #require(host.composer.draft.isEmpty && !host.composer.isComposing)
            host.type("this ")
            #expect(host.document == "this", "\(host.document)")
        }
    }

    @Test func twoEnglishWordsInAFollowUpKeepTheirSpace() async throws {
        try await withInterfaceLanguage("en") {
            let host = try followUp()
            host.type("summarize ")
            #expect(host.composer.refineLine == "summarize", "\(host.composer.refineLine ?? "-")")
            host.type("this ")
            #expect(host.composer.refineLine == "summarize this", "\(host.composer.refineLine ?? "-")")
        }
    }

    @Test func twoEnglishWordsInThePlainFieldKeepTheirSpace() async throws {
        await withInterfaceLanguage("en") {
            let host = host()
            host.type("hello hello ")
            #expect(host.document == "hello hello", "\(host.document)")
        }
    }
}
