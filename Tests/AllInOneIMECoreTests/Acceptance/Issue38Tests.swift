import Foundation
import Testing
@testable import AllInOneIMECore

private enum Issue38 {
    static let cutOff = ["RECITATION", "OTHER", "LANGUAGE"]

    static func chunk(_ text: String, finish: String? = nil) -> String {
        var candidate: [String: Any] = ["content": ["role": "model", "parts": [["text": text]]], "index": 0]
        if let finish { candidate["finishReason"] = finish }
        let object: [String: Any] = ["candidates": [candidate],
                                     "usageMetadata": ["promptTokenCount": 40, "candidatesTokenCount": 12]]
        let data = try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    static func serve(_ host: String, _ texts: [String], finish: String) {
        let chunks = texts.enumerated().map { i, text in chunk(text, finish: i == texts.count - 1 ? finish : nil) }
        let sse = chunks.map { "data: \($0)\r\n\r\n" }.joined()
        StubURLProtocol.register(host: host, .init(status: 200, headers: ["Content-Type": "text/event-stream"],
                                                   chunks: [Data(sse.utf8)]))
    }

    static func converter(_ host: String) -> Converter {
        var config = Config.default
        config.provider = .gemini
        config.gemini.baseURL = "https://\(host)"
        let fixed = config
        return Converter(client: BedrockClient(session: StubURLProtocol.session()), loadConfig: { fixed },
                         loadKey: { provider, _ in provider == .gemini ? "test-key" : nil })
    }

    static func ask(_ stream: AsyncThrowingStream<ConversionUpdate, Error>) async -> Result<ConversionUpdate?, Error> {
        do {
            var final: ConversionUpdate?
            for try await update in stream where update.isFinal { final = update }
            return .success(final)
        } catch {
            return .failure(error)
        }
    }

    static func fromCache(_ result: Result<ConversionUpdate?, Error>) -> Bool {
        if case let .success(update?) = result { return update.fromCache }
        return false
    }

    static func describe(_ result: Result<ConversionUpdate?, Error>) -> String {
        switch result {
        case let .success(update): return update.map { "\($0.rawText.debugDescription), from cache: \($0.fromCache)" } ?? "no answer"
        case let .failure(error): return "\(error)"
        }
    }

    static func host(_ entry: String, _ reason: String) -> String { "issue38-\(entry)-\(reason.lowercased()).test" }
}

@Suite struct Issue38Tests {

    @Test(arguments: Issue38.cutOff)
    func aChunkThatStopsEarlyIsNotANormalEnd(reason: String) {
        let payload = Issue38.chunk("The opening lines of the song go like", finish: reason)
        let events: [BedrockStreamEvent]
        do {
            events = try HTTPProviders.events(fromData: payload, provider: .gemini)
        } catch {
            return
        }
        #expect(events.last == .messageStop(reason: "max_tokens"),
                "\(reason) ends the answer as if it were whole: \(events)")
    }

    @Test func stopIsANormalEndAndMaxTokensTheLimit() throws {
        let stop = try HTTPProviders.events(fromData: Issue38.chunk("Done.", finish: "STOP"), provider: .gemini)
        #expect(stop.first == .textDelta("Done."))
        if case let .messageStop(reason)? = stop.last { #expect(reason != "max_tokens") } else { Issue.record("no stop: \(stop)") }
        let limit = try HTTPProviders.events(fromData: Issue38.chunk("Cut", finish: "MAX_TOKENS"), provider: .gemini)
        #expect(limit.last == .messageStop(reason: "max_tokens"))
    }

    @Test(arguments: Issue38.cutOff)
    func aQuestionCutOffIsNotCached(reason: String) async throws {
        let host = Issue38.host("question", reason)
        Issue38.serve(host, ["The opening lines of the song are:\n", "Is this the real life? Is this just"], finish: reason)
        let converter = Issue38.converter(host)
        let first = await Issue38.ask(converter.generate(.question, input: "what are the lyrics of bohemian rhapsody"))
        let asked = StubURLProtocol.requests(host: host).count
        #expect(asked >= 1)
        let again = await Issue38.ask(converter.generate(.question, input: "what are the lyrics of bohemian rhapsody"))
        let cached = Issue38.fromCache(again)
        #expect(!cached, "the answer cut off for \(reason) came back from the cache")
        #expect(StubURLProtocol.requests(host: host).count > asked, "asked again, Gemini wasn't (\(reason)); first: \(Issue38.describe(first))")
    }

    @Test(arguments: Issue38.cutOff)
    func aConversionCutOffIsNotCached(reason: String) async throws {
        let host = Issue38.host("convert", reason)
        Issue38.serve(host, ["```drafts\nThanks for all your help.\n---\n", "You worked so"], finish: reason)
        let converter = Issue38.converter(host)
        let first = await Issue38.ask(converter.convert("辛苦了"))
        if case let .success(update?) = first {
            #expect(!AIDrafts.versions(update.result).contains("You worked so"),
                    "the version cut off for \(reason) is offered as finished: \(update.result.versions)")
        }
        let asked = StubURLProtocol.requests(host: host).count
        #expect(asked >= 1)
        let again = await Issue38.ask(converter.convert("辛苦了"))
        let cached = Issue38.fromCache(again)
        #expect(!cached, "the result cut off for \(reason) came back from the cache")
        #expect(StubURLProtocol.requests(host: host).count > asked, "asked again, Gemini wasn't (\(reason)); first: \(Issue38.describe(first))")
    }

    @Test(arguments: Issue38.cutOff)
    func repliesCutOffAreNotCached(reason: String) async throws {
        let host = Issue38.host("reply", reason)
        Issue38.serve(host, ["<reply>Sounds good, see you then!</reply>\n", "<reply>Thanks for letting me"], finish: reason)
        let converter = Issue38.converter(host)
        let first = await Issue38.ask(converter.generate(.reply, input: "Can we meet at 3pm tomorrow?"))
        let asked = StubURLProtocol.requests(host: host).count
        #expect(asked >= 1)
        let again = await Issue38.ask(converter.generate(.reply, input: "Can we meet at 3pm tomorrow?"))
        let cached = Issue38.fromCache(again)
        #expect(!cached, "the replies cut off for \(reason) came back from the cache")
        #expect(StubURLProtocol.requests(host: host).count > asked, "asked again, Gemini wasn't (\(reason)); first: \(Issue38.describe(first))")
    }

    @Test(arguments: Issue38.cutOff)
    func aTranslationAsYouTypeCutOffIsNotCached(reason: String) async throws {
        let host = Issue38.host("translatemode", reason)
        Issue38.serve(host, ["EN: Thank you for all", " your hard"], finish: reason)
        let converter = Issue38.converter(host)
        let first = await Issue38.ask(converter.translateMode("感谢你的辛苦付出", target: .english))
        let asked = StubURLProtocol.requests(host: host).count
        #expect(asked >= 1)
        let again = await Issue38.ask(converter.translateMode("感谢你的辛苦付出", target: .english))
        let cached = Issue38.fromCache(again)
        #expect(!cached, "the translation cut off for \(reason) came back from the cache")
        #expect(StubURLProtocol.requests(host: host).count > asked, "asked again, Gemini wasn't (\(reason)); first: \(Issue38.describe(first))")
    }

    @Test func answersEndedWithStopAreCached() async throws {
        let question = Issue38.host("question", "STOP")
        Issue38.serve(question, ["The opening lines of the song are:\n", "Is this the real life?"], finish: "STOP")
        let questions = Issue38.converter(question)
        _ = await Issue38.ask(questions.generate(.question, input: "what are the lyrics of bohemian rhapsody"))
        let asked = await Issue38.ask(questions.generate(.question, input: "what are the lyrics of bohemian rhapsody"))
        #expect(Issue38.fromCache(asked), "\(Issue38.describe(asked))")
        #expect(StubURLProtocol.requests(host: question).count == 1)

        let convert = Issue38.host("convert", "STOP")
        Issue38.serve(convert, ["```drafts\nThanks for all your help.\n---\n", "You worked so hard.\n```"], finish: "STOP")
        let converter = Issue38.converter(convert)
        await UIText.$scopedLanguage.withValue("en") {
            let first = await Issue38.ask(converter.convert("辛苦了"))
            if case let .success(update?) = first {
                #expect(AIDrafts.versions(update.result) == ["Thanks for all your help.", "You worked so hard."])
            } else {
                Issue.record("\(Issue38.describe(first))")
            }
            let again = await Issue38.ask(converter.convert("辛苦了"))
            #expect(Issue38.fromCache(again), "\(Issue38.describe(again))")
        }
        #expect(StubURLProtocol.requests(host: convert).count == 1)
    }
}
