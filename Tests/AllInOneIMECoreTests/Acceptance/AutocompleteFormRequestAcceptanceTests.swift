import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct AutocompleteFormRequestAcceptanceTests {
    typealias Form = AutocompleteForm

    static func asksForTheForm(_ system: String) -> Bool {
        let rules = system.components(separatedBy: "\n"), empty = Form.marked("")
        let words = rules.contains { $0.contains(Form.opening) && $0.contains(Form.closing) && !$0.contains(empty) }
        return words && rules.contains { $0.contains(empty) && $0.contains("can't tell") && $0.contains("fact") }
    }

    static let apps: [String?] = ["com.tinyspeck.slackmacgap", "com.apple.mail", nil]
    static let drafts = ["Hi Bob, can you", "这周五晚上我们", "Vielen Dank für die schnelle Antwort. Wir sehen uns", "明日の会議は"]

    @Test(arguments: apps, drafts)
    func theRequestAsksForTheWordsBetweenTheMarks(_ app: String?, _ draft: String) {
        let request = Prompt.autocompleteRequest(Autocomplete.Context(before: draft), app: app)
        let system = request.system.map(\.text).joined(separator: "\n")
        #expect(Self.asksForTheForm(system), "\(system)")
        #expect(request.messages.map { $0.content.map(\.text) } == [["<before>\(draft)</before>"]])
    }

    static func texts(in value: Any) -> [String] {
        switch value {
        case let text as String: [text]
        case let list as [Any]: list.flatMap(texts)
        case let object as [String: Any]: object.values.flatMap(texts)
        default: []
        }
    }

    @Test(arguments: [Provider.anthropic, .openai, .gemini, .bedrock])
    func everyProviderIsAskedForThem(_ provider: Provider) async throws {
        let region = "form-asked"
        let host = provider == .bedrock ? "bedrock-runtime.\(region).amazonaws.com" : "form-asked-\(provider.rawValue).example"
        StubURLProtocol.register(host: host, .init(status: 200, headers: ["Content-Type": "text/event-stream"], chunks: []))
        var config = Config.default
        config.provider = provider
        let settings = ProviderSettings(model: "small", baseURL: "https://\(host)")
        (config.anthropic, config.openai, config.gemini) = (settings, settings, settings)
        (config.modelId, config.region, config.awsProfile) = ("amazon.nova-lite-v1:0", region, "test")
        let model = ContinuingModel { _ in " never asked." }
        _ = try? await AutocompleteTests.stubbed(config, model: model).autocomplete(Autocomplete.Context(before: Form.before), app: nil)
        let sent = Self.texts(in: try AutocompleteTests.sent(to: host))
        #expect(sent.contains { Self.asksForTheForm($0) }, "\(sent)")
        #expect(sent.contains("<before>\(Form.before)</before>") && model.requests.isEmpty)
    }

    static func onDevice(_ place: String, _ start: String) -> String {
        """
        You are the autocomplete of a text field: you suggest the next words the user is about to type, shown in gray after the caret. \
        The text is \(place). The text before the caret is between <before> and </before>. The text between <after> and </after>, if any, \
        is already in the field after the caret: never write it.

        Rules:
        - Answer with only the words that come right after the caret, as plain text: no tags, no quotes, no explanations.
        - Write as the user, going on with their own text: never reply to it, answer it or greet them.
        - \(start)
        - Never repeat the text before the caret.
        - Use the same language, tone and style as the text.
        - At most one sentence, ending where that sentence ends; at most 12 words (25 characters in Chinese or Japanese).
        - If you can't tell how it goes on, answer with nothing at all.
        """
    }

    static let noSpace = "If the text stops inside a word, first finish that word. Never start with a space: one is put in where a new word starts."
    static let ownSpace = "If the text stops inside a word, first finish that word, with no space before it; otherwise start with a space "
        + "before the next word (none in Chinese or Japanese)."

    @Test(arguments: [("com.tinyspeck.slackmacgap", "a chat message"), ("com.apple.mail", "an email"),
                      ("com.apple.Notes", "a document or a text field")])
    func theOnDeviceModelIsAskedAsBefore(_ app: String, _ place: String) {
        for (draft, start) in [("Hi Bob, can you", Self.noSpace), ("这周五晚上我们", Self.ownSpace)] {
            let request = Prompt.autocompleteRequest(Autocomplete.Context(before: draft), app: app, onDevice: true)
            #expect(request.system.map(\.text) == [Self.onDevice(place, start)])
            #expect(request.messages.count > 1 && !String(describing: request).contains("continuation"), "\(request)")
        }
    }

    @Test func theOnDeviceModelsPlainWordsAreOffered() async throws {
        var config = Config.default
        config.provider = .apple
        let model = ContinuingModel { _ in "next Wednesday? I can bring the slides." }
        let answer = try await AutocompleteTests.stubbed(config, model: model).autocomplete(Autocomplete.Context(before: Form.before), app: nil)
        #expect(answer.route == .onDevice && answer.text == Form.sentence)
        #expect(model.requests.count == 1 && !String(describing: model.requests).contains("continuation"), "\(model.requests)")
    }
}
