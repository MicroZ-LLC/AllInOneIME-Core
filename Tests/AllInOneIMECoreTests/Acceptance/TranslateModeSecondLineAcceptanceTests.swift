import Foundation
import Testing
@testable import AllInOneIMECore

struct TranslateModeSecondLineAcceptanceTests {
    static let japanese = OutputLanguage("ja")
    static let taggedLines = ["NOTE: 電話して", "TODO: 牛乳を買う", "PS: また明日", "WARNING：滑ります"]
    static let layouts = ["JA: 一行目\n", "JA:\n一行目\n"]
    static let severalLines = ["first line\nNOTE: call me", "first line\r\nNOTE: call me", "\none\n\nthree\n", "one\ntwo\nthree"]
    static let oneLine = ["first line", "first line\n", "\n\nfirst line\r\n", "  first line  \n "]

    static func parsed(_ answer: String, ofOneLine: Bool, stopReason: String? = nil) -> [String] {
        Converter.finalResult(answer, stopReason: stopReason, output: nil, translations: [japanese], ofOneLine: ofOneLine)
            .translations.map(\.line.text)
    }

    static func config() -> Config {
        var config = Config.default
        config.provider = .apple
        config.setOrder([japanese])
        return config
    }

    static func translated(_ input: String, answer: String) async throws -> [String] {
        let config = config(), model = StubAppleModel(answer: [answer])
        let converter = Converter(loadConfig: { config }, appleModel: model)
        var final: ConversionUpdate?
        for try await update in converter.translateMode(input, target: japanese) where update.isFinal { final = update }
        #expect(model.requests.count == 1)
        return try #require(final).result.translations.map(\.line.text)
    }

    @Test(arguments: taggedLines, layouts)
    func ofSeveralLinesBothLinesStay(_ line: String, _ layout: String) {
        #expect(Self.parsed(layout + line, ofOneLine: false) == ["一行目\n" + line])
        #expect(Self.parsed(layout + line + "\n三行目", ofOneLine: false) == ["一行目\n" + line + "\n三行目"])
    }

    @Test func aTagWithItsTextBelowItStaysToo() {
        #expect(Self.parsed("JA: 一行目\nNOTE:\n電話して", ofOneLine: false) == ["一行目\nNOTE:\n電話して"])
    }

    @Test(arguments: taggedLines, layouts)
    func theModeKeepsBothLinesOfATextOfSeveralLines(_ line: String, _ layout: String) async throws {
        for input in Self.severalLines {
            #expect(try await Self.translated(input, answer: layout + line) == ["一行目\n" + line], "\(input.debugDescription)")
        }
    }

    @Test(arguments: ["NOTE: 電話して", "TODO: 牛乳を買う", "WARNING：滑ります", "NOTE: this is polite"])
    func afterAOneLineAnswerToOneLineAnUnknownTagIsLeftOut(_ line: String) async throws {
        #expect(Self.parsed("JA: 一行目\n" + line, ofOneLine: true) == ["一行目"])
        for input in Self.oneLine {
            #expect(try await Self.translated(input, answer: "JA: 一行目\n" + line) == ["一行目"], "\(input.debugDescription)")
        }
    }

    @Test(arguments: [true, false])
    func aKnownTagEndsTheTextBeforeIt(ofOneLine: Bool) {
        for known in ["EN: first line", "ZH: 第一行", "FR: première ligne"] {
            #expect(Self.parsed("JA: 一行目\n" + known, ofOneLine: ofOneLine) == ["一行目"], "\(known)")
            #expect(Self.parsed("JA: 一行目\n" + known + "\nNOTE: x", ofOneLine: ofOneLine) == ["一行目"], "\(known)")
        }
    }

    @Test func aKnownTagEndsTheTextInTheModeToo() async throws {
        for input in Self.severalLines + Self.oneLine {
            #expect(try await Self.translated(input, answer: "JA: 一行目\nEN: first line") == ["一行目"], "\(input.debugDescription)")
        }
    }

    @Test(arguments: [true, false])
    func anAnswerThatWasCutDropsTheUnfinishedText(ofOneLine: Bool) {
        for cut in ["JA: 一行", "JA: 一行目\n二行", "JA: 一行目\nNOTE: 電", "JA:\n一行目\nNOTE"] {
            #expect(Self.parsed(cut, ofOneLine: ofOneLine, stopReason: "max_tokens") == [], "\(cut.debugDescription)")
        }
        let finished = Self.parsed("JA: 一行目\nNOTE: 電話して\nEN: fir", ofOneLine: ofOneLine, stopReason: "max_tokens")
        #expect(finished == [ofOneLine ? "一行目" : "一行目\nNOTE: 電話して"])
    }

    @Test(arguments: ["EN: Hello.\nNOTE: polite", "EN: Hello.\nThe second line.\nNOTE: x", "EN:\nHello.\nTODO: x",
                      "EN: One.\nPOLISH: 一。\nWARNING: x\nEN: Two.", "Hello\nNOTE: x", "NOTE: x", ""])
    func withoutTheNewArgumentTheAnswerIsReadAsOfOneLine(_ answer: String) {
        for isFinal in [true, false] {
            #expect(CandidateParser.parse(answer, isFinal: isFinal) == CandidateParser.parse(answer, isFinal: isFinal, ofOneLine: true))
        }
        #expect(Converter.finalResult(answer, stopReason: nil) == CandidateParser.parse(answer, isFinal: true))
    }

    @Test func theVersionsAndRewritesOfTheConverterAreReadAsBefore() async throws {
        #expect(CandidateParser.parse("EN: Hello.\nNOTE: polite", isFinal: true).versions.map(\.text) == ["Hello."])
        #expect(CandidateParser.parse("POLISH: 你好。\nNOTE: polite", isFinal: true).rewrites.map(\.line.text) == ["你好。"])
        var config = Self.config()
        config.setOrder([OutputLanguage.english])
        let settled = config
        for mode in [WritingMode.both, .translate] {
            let converter = Converter(loadConfig: { settled }, appleModel: StubAppleModel(answer: ["Hello.\nNOTE: call me"]))
            var final: ConversionUpdate?
            for try await update in converter.convert("你好。\n打电话给我", mode: mode) where update.isFinal { final = update }
            #expect(final?.result.versions.map(\.text) == ["Hello.\nNOTE: call me"], "\(mode): \(String(describing: final?.result))")
        }
    }
}
