import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct CloudAutocompleteRequestAcceptanceTests {
    static func send(_ context: Autocomplete.Context, app: String = ESRig.chatApp, _ change: (inout Config) -> Void = { _ in }) async throws
        -> (request: URLRequest, body: String, answer: Autocomplete.Answer) {
        try await CloudAutocomplete.whileOnMac {
            let config = CloudAutocomplete.config(change), stub = StubHTTP(), model = ContinuingModel()
            stub.register(host: CloudAutocomplete.host, CloudAutocomplete.answers(" tomorrow at noon."))
            let converter = CloudAutocomplete.converter(stub, key: CloudAutocomplete.session, model: model) { config }
            let answer = try await converter.autocomplete(context, app: app)
            #expect(stub.allRequests.count == 1 && model.requests.isEmpty)
            let request = try #require(stub.allRequests.first)
            return (request, RedactionTests.body(request), answer)
        }
    }

    @Test func r5_theRequestGoesToCompleteInTheShapeOfAChatRequest() async throws {
        let sent = try await Self.send(Autocomplete.Context(before: CloudAutocomplete.draft))
        #expect(sent.request.httpMethod == "POST")
        #expect(sent.request.url?.absoluteString == HostedService.baseURL + "/complete")
        #expect(sent.request.value(forHTTPHeaderField: "Authorization") == "Bearer " + CloudAutocomplete.session)
        let body = AutocompleteChatSend.json(sent.body)
        #expect(Set(body.keys) == ["system", "messages", "inferenceConfig"], "\(body.keys.sorted())")
        let messages = try #require(body["messages"] as? [[String: Any]])
        #expect(messages.first?["role"] as? String == "user" && messages.last?["role"] as? String == "user")
        let limits = try #require(body["inferenceConfig"] as? [String: Any])
        let most = try #require(limits["maxTokens"] as? Int)
        #expect((1...96).contains(most), "\(most)")
        #expect(sent.answer.route == .cloud(.hosted) && sent.answer.text == " tomorrow at noon.")
    }

    static let contexts: [Autocomplete.Context] = [
        .init(before: "Sounds good, see you"),
        .init(before: "Hi Mia,\nThe report is", after: "\nBest regards"),
        .init(before: "好的，我先订"),
        .init(before: "Sounds good, see you", messages: AutocompleteChatRig.friday),
        .init(before: "Mail zoe@example.org about Zorquil and", messages: [.init(speaker: .unknown, text: "Alex Chen 10:02 AM Is Zorquil ready?")]),
    ]

    @Test(arguments: contexts, [ESRig.chatApp, "com.apple.mail", ESRig.editor])
    func r5_whateverAITheCommandsUseThePromptIsTheSame(_ context: Autocomplete.Context, app: String) async throws {
        let sent = try await Self.send(context, app: app) { $0.redaction = RedactionSettings(enabled: true, customWords: ["Zorquil"]) }
        let other = await AutocompleteChatSend.send(context, config: AutocompleteChatSend.config(words: ["Zorquil"]) { $0.provider = .bedrock }, app: app)
        #expect(AutocompleteChatSend.system(in: sent.body) == AutocompleteChatSend.system(in: other.body))
        #expect(AutocompleteChatSend.user(in: sent.body) == AutocompleteChatSend.user(in: other.body))
    }

    @Test func r5_hiddenWordsAreReplacedInTheTextAndInTheMessages() async throws {
        let context = Self.contexts[4]
        let sent = try await Self.send(context) { $0.redaction = RedactionSettings(enabled: true, customWords: ["Zorquil"]) }
        #expect(!sent.body.contains("Zorquil") && !sent.body.contains("zoe@example.org"), "\(sent.body)")
        #expect(sent.body.contains("[ITEM_1]") && sent.body.contains("[EMAIL_1]"))
    }

    struct Large: Sendable, CustomTestStringConvertible {
        var testDescription: String
        var text: String
        var message: String
        var count = 1
    }

    static let largest = [
        Large(testDescription: "words", text: "word and ", message: String(repeating: "word and ", count: 78)),
        Large(testDescription: "Chinese", text: "我们明天", message: String(repeating: "我们明天", count: 175)),
        Large(testDescription: "emoji", text: "😀 ok ", message: String(repeating: "😀 ok ", count: 140)),
        Large(testDescription: "markup in the messages", text: "word and ", message: String(repeating: "<b> & </b> ", count: 63)),
        Large(testDescription: "nothing but signs in the messages", text: "word and ", message: String(repeating: "&", count: 700)),
        Large(testDescription: "many short messages", text: "word and ", message: "ok", count: 233),
    ]

    @Test(arguments: largest, [ESRig.chatApp, "com.apple.mail"])
    func r5_theLargestRequestFitsWhatTheServiceTakes(_ item: Large, app: String) async throws {
        let long = String(repeating: item.text, count: 400)
        let messages = (0..<item.count).map { _ in ChatTranscript.Message(speaker: .them, text: item.message) }
        let context = Autocomplete.Context(before: "zoe@example.org " + String(long.prefix(1484)), after: "\n" + String(long.prefix(199)),
                                           messages: messages)
        #expect(context.before.count == Autocomplete.beforeLimit && context.after.count == Autocomplete.afterLimit, "the premise")
        let sent = try await Self.send(context, app: app) { $0.redaction = RedactionSettings(enabled: true, customWords: ["Zorquil"]) }
        let characters = CloudAutocomplete.texts(AutocompleteChatSend.json(sent.body)).reduce(0) { $0 + $1.utf16.count }
        #expect(characters <= 8000, "\(characters) characters; the service refuses more than 8,000")
        #expect(sent.body.contains("<before>") && sent.body.contains("<conversation>") && sent.body.contains("[EMAIL_1]"), "\(sent.body)")
    }

    @Test func r5_inAChatTheLastMessagesGoAlong() async {
        await withInterfaceLanguage("en") {
            CloudAutocomplete.onMac {
                var rig = CloudAutocompleteRig(app: ESRig.chatApp)
                rig.write()
                for _ in 1..<AutocompleteChatRig.attempts where !rig.user.contains("<conversation>") {
                    rig = CloudAutocompleteRig(app: ESRig.chatApp)
                    rig.write()
                }
                #expect(rig.reader.runs == 1 && rig.paths == ["/complete"])
                #expect(rig.user.contains("booked at three") && rig.user.contains("bring the slides"), "\(rig.user)")
            }
        }
    }

    enum NoMessages: String, CaseIterable, Sendable { case windowNotRead, editor, mail }

    @Test(arguments: NoMessages.allCases)
    func r5_whereTheRulesKeepTheMessagesOnlyTheTextGoes(_ which: NoMessages) async {
        await withInterfaceLanguage("en") {
            CloudAutocomplete.onMac {
                let app = [NoMessages.editor: ESRig.editor, .mail: "com.apple.mail"][which] ?? ESRig.chatApp
                let rig = CloudAutocompleteRig(CloudAutocomplete.config { if which == .windowNotRead { $0.agentPageContext = false } }, app: app)
                rig.write()
                #expect(rig.reader.runs == 0 && rig.paths == ["/complete"])
                #expect(rig.user == "<before>\(CloudAutocomplete.draft)</before>", "\(rig.user)")
            }
        }
    }

    @Test func r5_commandsStillGoToChat() async throws {
        let config = CloudAutocomplete.config(), stub = StubHTTP()
        stub.register(host: CloudAutocomplete.host, CloudAutocomplete.answers("Hello there."))
        let converter = CloudAutocomplete.converter(stub, key: CloudAutocomplete.session, model: ContinuingModel()) { config }
        for try await _ in converter.convert("hello there", mode: .improve) {}
        #expect(stub.allRequests.map { $0.url?.path } == ["/chat"])
    }

    @Test func r5_theOrdinaryRequestToTheServiceIsStillChat() throws {
        let body = Prompt.autocompleteRequest(Autocomplete.Context(before: CloudAutocomplete.draft), app: ESRig.editor)
        let request = try HTTPProviders.makeRequest(body, provider: .hosted, settings: ProviderSettings(baseURL: "https://svc.test"),
                                                    key: "test", maxTokens: 64, timeout: 4)
        #expect(request.url?.path == "/chat", "only the converter's autocomplete goes to /complete")
    }
}
