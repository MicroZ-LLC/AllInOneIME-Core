import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct TagOnlyAnswerAcceptanceTests {
    static let ownersTags = "<reasoning_effort>10</reasoning_effort>"
    static let patience: TimeInterval = 20
    static let quiet: TimeInterval = 0.8

    struct TagOnly: Sendable, CustomTestStringConvertible {
        var text: String
        var markers: [String]
        var testDescription: String { text.debugDescription }
    }

    static let tagOnlyAnswers: [TagOnly] = [
        TagOnly(text: ownersTags, markers: ["reasoning_effort"]),
        TagOnly(text: "<thinking>Let me look at the window first.</thinking>", markers: ["<thinking", "Let me look at the window"]),
        TagOnly(text: "<foo/>", markers: ["<foo"]),
        TagOnly(text: "\n  <reasoning_effort>10</reasoning_effort>\n<foo/>  \n", markers: ["reasoning_effort", "<foo"]),
        TagOnly(text: "<reasoning_effort>10", markers: ["reasoning_effort"]),
        TagOnly(text: "<thinking>Let me look", markers: ["<thinking", "Let me look"]),
    ]

    final class ScriptedModel: AppleModelBackend, @unchecked Sendable {
        let availability = AppleModelAvailability.available
        let contextSize = 4096
        let supportedLanguages: Set<String> = ["de", "en", "es", "fr", "ja", "ko", "zh"]
        private let state = Locked<(asked: [AppleModelRequest], script: [String])>(initialState: ([], []))

        var requests: [AppleModelRequest] { state.withLock { $0.asked } }
        func script(_ answers: [String]) { state.withLock { $0.script += answers } }

        func respond(to request: AppleModelRequest) -> AsyncThrowingStream<AppleModelSnapshot, Error> {
            let answer = state.withLock { state -> String in
                state.asked.append(request)
                return state.script.isEmpty ? "Fallback answer." : state.script.removeFirst()
            }
            return AsyncThrowingStream { continuation in
                continuation.yield(AppleModelSnapshot(text: answer))
                continuation.finish()
            }
        }
    }

    enum Backend: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case onDevice = "the on-device model"
        case provider = "the Claude API"
        var testDescription: String { rawValue }
    }

    final class Rig {
        let host: FakeHost
        let backend: Backend
        let model = ScriptedModel()
        let stub = "tag-only-\(UUID().uuidString.lowercased()).test"

        init(_ backend: Backend, configure: (inout Config) -> Void = { _ in }) {
            self.backend = backend
            var config = Config.default
            config.uiLanguage = "en"
            config.setOrder([Language.chinese, .english])
            config.claudeInBackground = false
            config.commandTrigger = "@"
            config.questionBackend = nil
            switch backend {
            case .onDevice: config.provider = .apple
            case .provider:
                config.provider = .anthropic
                config.anthropic = ProviderSettings(baseURL: "https://\(stub)")
            }
            configure(&config)
            let fixed = config, engine = FakeEngine()
            let converter = Converter(client: BedrockClient(session: QCStubProtocol.session()), loadConfig: { fixed },
                                      loadCredentials: { _ in throw CocoaError(.userCancelled) },
                                      loadKey: { _, _ in "sk-test-EXAMPLE" }, loadJargon: { _ in [] }, appleModel: model,
                                      hasAWSProfile: { _ in false })
            var services = SessionServices(converter: converter, loadSettings: { fixed })
            services.levelOne = { .engine(engine) }
            services.page = { _ in nil }
            host = FakeHost(services: services)
            host.focus()
            host.composer.setInputMode(.english)
        }

        func script(_ answers: String...) {
            switch backend {
            case .onDevice: model.script(answers)
            case .provider: for answer in answers { QCStubProtocol.enqueue(stub, .answer(answer)) }
            }
        }

        var requests: Int {
            switch backend {
            case .onDevice: model.requests.count
            case .provider: QCStubProtocol.bodies(stub).count
            }
        }

        func pick(_ name: String) {
            host.type("@" + name)
            host.press(FakeHost.tab)
        }

        func ask(_ text: String) {
            pick("question")
            host.type(text)
            host.press(FakeHost.enter)
        }

        func followUp(_ text: String) {
            host.type(text)
            host.press(FakeHost.enter)
        }

        func improve(_ text: String) {
            pick("improve")
            host.type(text)
            host.press(FakeHost.enter)
        }

        func reply(to message: String) -> Bool {
            host.clipboard = .text(message)
            pick("reply")
            host.press(FakeHost.controlV)
            let host = self.host
            let attached = host.settle(timeout: TagOnlyAnswerAcceptanceTests.patience) {
                host.panel?.header.contains { $0.contains("Copied message") } ?? false
            }
            host.press(FakeHost.enter)
            return attached
        }

        var answering: Bool {
            if case .translating = host.composer.phase { return true }
            return false
        }

        var failureShown: Bool {
            if case .error? = host.panel?.status { return true }
            return false
        }

        var panelText: String { host.panel.map(FrontContextAcceptanceTests.text(of:)) ?? "" }

        var panelsShown: [String] {
            host.outputs.compactMap { output in
                if case let .panel(model?) = output { return FrontContextAcceptanceTests.text(of: model) }
                return nil
            }
        }

        var inserted: [String] {
            host.outputs.compactMap { output in
                switch output {
                case let .commit(text), let .commitAfterKey(text), let .typeOut(text), let .replace(text, _): return text
                default: return nil
                }
            }
        }

        @discardableResult
        func settle(_ timeout: TimeInterval = TagOnlyAnswerAcceptanceTests.patience, until condition: () -> Bool) -> Bool {
            host.settle(timeout: timeout, until: condition)
        }

        func wait(_ seconds: TimeInterval = TagOnlyAnswerAcceptanceTests.quiet) { host.settle(timeout: seconds) { false } }

        @discardableResult
        func shows(_ text: String) -> Bool {
            let shown = settle { !answering && panelText.contains(text) }
            wait()
            return shown
        }

        @discardableResult
        func fails() -> Bool {
            let failed = settle { !answering && failureShown }
            wait()
            return failed
        }
    }

    static func expectNeverShownOrInserted(_ rig: Rig, _ markers: [String], sourceLocation: SourceLocation = #_sourceLocation) {
        let shown = rig.panelsShown.filter { panel in markers.contains { panel.contains($0) } }
        #expect(shown.isEmpty, "the tag-only answer was shown: \(shown.prefix(3))", sourceLocation: sourceLocation)
        let inserted = rig.inserted.filter { text in markers.contains { text.contains($0) } }
        #expect(inserted.isEmpty, "the tag-only answer was inserted: \(inserted)", sourceLocation: sourceLocation)
        #expect(!markers.contains { rig.host.document.contains($0) }, "in the field: \(rig.host.document)",
                sourceLocation: sourceLocation)
    }

    @Test(arguments: Backend.allCases, tagOnlyAnswers)
    func question_tagOnlyThenAnAnswer_asksAgainOnceAndShowsTheAnswer(backend: Backend, tags: TagOnly) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(backend)
            rig.script(tags.text, "Rust is a systems language.")
            rig.ask("what is rust")
            let shown = rig.shows("Rust is a systems language.")
            #expect(rig.requests == 2, "requests: \(rig.requests) (one ask, then once again)")
            #expect(shown, "the second answer isn't shown: \(rig.panelText)")
            Self.expectNeverShownOrInserted(rig, tags.markers)
            #expect(rig.host.composer.chatRounds.map(\.answer) == ["Rust is a systems language."],
                    "the conversation: \(rig.host.composer.chatRounds)")
            try #require(shown)
            rig.host.press(acceptanceShiftReturn)
            #expect(rig.inserted == ["Rust is a systems language."], "inserted: \(rig.inserted)")
            Self.expectNeverShownOrInserted(rig, tags.markers)
        }
    }

    @Test(arguments: Backend.allCases, ["<thinking>still thinking</thinking>", "", "  \n "])
    func question_tagOnlyTwice_failsAfterTwoRequests(backend: Backend, second: String) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(backend)
            rig.script(Self.ownersTags, second)
            rig.ask("what is rust")
            let failed = rig.fails()
            #expect(rig.requests == 2, "requests: \(rig.requests) (one ask, then once again, then no more)")
            #expect(failed, "no failure shown: \(rig.panelText)")
            Self.expectNeverShownOrInserted(rig, ["reasoning_effort", "<thinking", "still thinking"])
            #expect(rig.host.composer.chatRounds.allSatisfy { $0.answer.isEmpty }, "an answer: \(rig.host.composer.chatRounds)")
        }
    }

    @Test func question_failureAfterTagOnlyTwice_retriesOnce() async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(.onDevice)
            rig.script(Self.ownersTags, Self.ownersTags, "Rust is a systems language.")
            rig.ask("what is rust")
            let failed = rig.fails()
            #expect(rig.requests == 2, "requests before the retry: \(rig.requests)")
            try #require(failed, "no failure shown: \(rig.panelText)")
            rig.host.press(FakeHost.space)
            let shown = rig.shows("Rust is a systems language.")
            #expect(shown, "the retry's answer isn't shown: \(rig.panelText)")
            #expect(rig.requests == 3, "requests after the retry: \(rig.requests) (exactly one more)")
            Self.expectNeverShownOrInserted(rig, ["reasoning_effort"])
        }
    }

    @Test(arguments: Backend.allCases, ["Rust is a systems language.", "Use <br> here to break the line.",
                                        "Wrap it like this:\n<p>Hello</p>", "<b>Rust</b> is a systems language.",
                                        "<answer>The capital is Paris.</answer>", "<translation>Bonjour le monde</translation>",
                                        "<回答>今天下雨。</回答>"])
    func question_realText_oneRequestShownAsItCame(backend: Backend, answer: String) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(backend)
            rig.script(answer)
            rig.ask("what is rust")
            let shown = rig.settle { !rig.answering && rig.host.composer.chatRounds.first?.answer == answer }
            rig.wait()
            #expect(shown, "the answer isn't the conversation's: \(rig.host.composer.chatRounds)")
            #expect(rig.requests == 1, "requests: \(rig.requests)")
            #expect(!rig.failureShown, "a failure shown: \(rig.panelText)")
            rig.host.press(acceptanceShiftReturn)
            #expect(rig.inserted == [answer], "inserted: \(rig.inserted)")
        }
    }

    static let htmlList = CustomCommand(name: "fruits", type: .prompt,
                                        prompt: "Answer as an HTML list, one item per fruit, nothing else.")

    @Test(arguments: Backend.allCases)
    func customPrompt_htmlListAnswer_oneRequestInsertedAsIs(backend: Backend) async throws {
        try await withInterfaceLanguage("en") {
            let list = "<ul>\n<li>apples</li>\n<li>pears</li>\n</ul>"
            let rig = Rig(backend) { $0.customCommands = [Self.htmlList] }
            rig.script(list)
            rig.pick("fruits")
            rig.host.type("two fruits")
            rig.host.press(FakeHost.enter)
            let shown = rig.settle { !rig.answering && rig.panelText.contains("apples") && rig.panelText.contains("pears") }
            rig.wait()
            #expect(rig.requests == 1, "requests: \(rig.requests)")
            #expect(shown && !rig.failureShown, "the list isn't shown as the answer: \(rig.panelText)")
            try #require(shown)
            rig.host.press(FakeHost.enter)
            #expect(rig.inserted == [list], "inserted: \(rig.inserted)")
        }
    }

    @Test(arguments: Backend.allCases)
    func questionFollowUp_tagOnlyThenAnAnswer_asksTheRoundAgainOnce(backend: Backend) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(backend)
            rig.script("Rust is a systems language.", Self.ownersTags, "Rust: fast and safe.")
            rig.ask("what is rust")
            try #require(rig.shows("Rust is a systems language."), "the premise: round 1 answered: \(rig.panelText)")
            try #require(rig.requests == 1, "the premise: one request for round 1: \(rig.requests)")
            rig.followUp("shorter")
            let shown = rig.shows("Rust: fast and safe.")
            #expect(rig.requests == 3, "requests: \(rig.requests) (round 1, round 2, round 2 once again)")
            #expect(shown, "round 2's second answer isn't shown: \(rig.panelText)")
            #expect(rig.host.composer.chatRounds.map(\.answer) == ["Rust is a systems language.", "Rust: fast and safe."],
                    "the conversation: \(rig.host.composer.chatRounds)")
            Self.expectNeverShownOrInserted(rig, ["reasoning_effort"])
        }
    }

    @Test(arguments: Backend.allCases)
    func questionFollowUp_tagOnlyTwice_failsTheRoundAfterTwoRequests(backend: Backend) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(backend)
            rig.script("Rust is a systems language.", Self.ownersTags, "<foo/>")
            rig.ask("what is rust")
            try #require(rig.shows("Rust is a systems language."), "the premise: round 1 answered: \(rig.panelText)")
            rig.followUp("shorter")
            let failed = rig.fails()
            #expect(rig.requests == 3, "requests: \(rig.requests) (round 1, round 2, round 2 once again, no more)")
            #expect(failed, "no failure shown: \(rig.panelText)")
            #expect(rig.host.composer.chatRounds.first?.answer == "Rust is a systems language.",
                    "round 1's answer: \(rig.host.composer.chatRounds)")
            #expect(!rig.host.composer.chatRounds.dropFirst().contains { !$0.answer.isEmpty },
                    "an answer for round 2: \(rig.host.composer.chatRounds)")
            Self.expectNeverShownOrInserted(rig, ["reasoning_effort", "<foo"])
        }
    }

    @Test(arguments: Backend.allCases)
    func improve_tagOnlyThenVersions_asksAgainOnce(backend: Backend) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(backend)
            rig.script(Self.ownersTags, "I have an apple.")
            rig.improve("i has a apple")
            let shown = rig.shows("I have an apple.")
            #expect(rig.requests == 2, "requests: \(rig.requests) (one ask, then once again)")
            #expect(shown, "the second answer's version isn't shown: \(rig.panelText)")
            Self.expectNeverShownOrInserted(rig, ["reasoning_effort"])
            try #require(shown)
            rig.host.press(acceptanceShiftReturn)
            #expect(rig.inserted == ["I have an apple."], "inserted: \(rig.inserted)")
            Self.expectNeverShownOrInserted(rig, ["reasoning_effort"])
        }
    }

    @Test(arguments: Backend.allCases)
    func improve_tagOnlyTwice_failsAfterTwoRequests(backend: Backend) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(backend)
            rig.script(Self.ownersTags, "<thinking>hmm</thinking>")
            rig.improve("i has a apple")
            let failed = rig.fails()
            #expect(rig.requests == 2, "requests: \(rig.requests) (one ask, then once again, no more)")
            #expect(failed, "no failure shown: \(rig.panelText)")
            #expect(!rig.host.composer.choices.contains { $0.kind != .original && !$0.text.isEmpty },
                    "versions offered: \(rig.host.composer.choices.map(\.text))")
            Self.expectNeverShownOrInserted(rig, ["reasoning_effort", "<thinking", "hmm"])
        }
    }

    @Test(arguments: Backend.allCases)
    func improve_realText_oneRequest(backend: Backend) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(backend)
            rig.script("I have an apple.")
            rig.improve("i has a apple")
            #expect(rig.shows("I have an apple."), "not shown: \(rig.panelText)")
            #expect(rig.requests == 1, "requests: \(rig.requests)")
        }
    }

    static let markedReplies = "<reply>Yes, see you at noon.</reply>\n<reply>Yes, still on.</reply>\n<reply>Can we make it one?</reply>"

    @Test(arguments: Backend.allCases)
    func reply_tagOnlyThenAReply_asksAgainOnce(backend: Backend) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(backend)
            rig.script(Self.ownersTags, Self.markedReplies)
            try #require(rig.reply(to: "Are we still on for lunch tomorrow?"), "the premise: the message attached: \(rig.panelText)")
            let shown = rig.shows("Yes, see you at noon.")
            #expect(rig.requests == 2, "requests: \(rig.requests) (one ask, then once again)")
            #expect(shown, "the second answer's reply isn't shown: \(rig.panelText)")
            Self.expectNeverShownOrInserted(rig, ["reasoning_effort"])
            try #require(shown)
            rig.host.press(FakeHost.enter)
            #expect(rig.inserted == ["Yes, see you at noon."], "inserted: \(rig.inserted)")
            Self.expectNeverShownOrInserted(rig, ["reasoning_effort"])
        }
    }

    @Test(arguments: Backend.allCases)
    func reply_tagOnlyTwice_failsAfterTwoRequests(backend: Backend) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(backend)
            rig.script(Self.ownersTags, Self.ownersTags)
            try #require(rig.reply(to: "Are we still on for lunch tomorrow?"), "the premise: the message attached: \(rig.panelText)")
            let failed = rig.fails()
            #expect(rig.requests == 2, "requests: \(rig.requests) (one ask, then once again, no more)")
            #expect(failed, "no failure shown: \(rig.panelText)")
            Self.expectNeverShownOrInserted(rig, ["reasoning_effort"])
        }
    }

    @Test(arguments: Backend.allCases)
    func reply_realText_oneRequest(backend: Backend) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(backend)
            rig.script(Self.markedReplies)
            try #require(rig.reply(to: "Are we still on for lunch tomorrow?"), "the premise: the message attached: \(rig.panelText)")
            #expect(rig.shows("Yes, see you at noon."), "not shown: \(rig.panelText)")
            #expect(rig.requests == 1, "requests: \(rig.requests)")
        }
    }

    let folder = TestScratch.temporary("tag-only-answer-\(UUID().uuidString)")
}
