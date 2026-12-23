import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct AgentQuestionRig {
    struct Reader: TextRecognizer {
        static let picture = PromptImage(data: Data("a made-up picture, not a real JPEG".utf8), mediaType: "image/jpeg")

        func recognize(image: Data, languages: [String]) async throws -> [RecognizedLine] { [] }
        func downscaled(_ image: Data, longSide: Int) -> PromptImage? { Self.picture }
    }

    struct Sent: Equatable {
        let text: String
        var pictures: [String] = []
    }

    static let pictureOnTheClipboard = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    static let patience = 2 * FakeHost.patience

    let fake: FakeClaude
    let host: FakeHost
    private let session: ClaudeSessionManager
    private let folder: URL

    init(fake: FakeClaude = FakeClaude(), startedBy launcher: (any ClaudeSessionLauncher)? = nil) {
        var config = Config.default
        config.uiLanguage = "en"
        config.setOrder([Language.chinese, .english])
        config.provider = .apple
        config.questionBackend = QuestionBackend(.claude)
        let fixed = config, folder = TestScratch.temporary("agent-question-\(UUID().uuidString)")
        let session = ClaudeSessionManager(launcher: launcher ?? fake, store: ClaudeSessionStore(directory: folder),
                                           answerClock: ManualClock(), userSettings: { nil })
        let converter = Converter(loadConfig: { fixed }, loadJargon: { _ in [] }, appleModel: StubAppleModel(answer: ["from the provider"]),
                                  questionSessions: [.claude: session])
        var services = SessionServices(converter: converter, loadSettings: { fixed })
        services.levelOne = { .engine(FakeEngine()) }
        services.recognizeText = Reader()
        services.keptResults = KeptResultStore(schedule: { _, _ in })
        host = FakeHost(services: services)
        (self.fake, self.session, self.folder) = (fake, session, folder)
        host.focus()
        host.composer.setInputMode(.english)
    }

    func end() {
        session.stop()
        try? FileManager.default.removeItem(at: folder)
    }

    var rows: [String] { host.panel?.rows.map(\.text) ?? [] }

    static func sent(to process: FakeClaude.Process) -> [Sent] {
        process.lines.compactMap { line in
            guard line["type"] as? String == "user", let message = line["message"] as? [String: Any] else { return nil }
            if let text = message["content"] as? String { return Sent(text: text) }
            let parts = message["content"] as? [[String: Any]] ?? []
            return Sent(text: parts.compactMap { $0["text"] as? String }.joined(separator: "\n"),
                        pictures: parts.compactMap { ($0["source"] as? [String: Any])?["data"] as? String })
        }
    }

    func openList() {
        host.press(FakeHost.at)
        host.fieldTold(KRRig.element)
    }

    func openQuestion() {
        openList()
        host.type("question")
        host.press(FakeHost.tab)
    }

    func ask(_ question: String) {
        openQuestion()
        host.type(question)
        host.press(FakeHost.enter)
    }

    func pasteThePicture(sourceLocation: SourceLocation = #_sourceLocation) throws {
        host.clipboard = .image(Self.pictureOnTheClipboard)
        host.press(FakeHost.controlV)
        let ready = host.settle(timeout: Self.patience) { if case .screenshot(.ready)? = host.composer.attachment { true } else { false } }
        try #require(ready, "the premise: the picture is in the question", sourceLocation: sourceLocation)
    }

    @discardableResult
    func answer(_ text: String, round: Int = 1, sourceLocation: SourceLocation = #_sourceLocation) throws -> FakeClaude.Process {
        let asked = host.settle(timeout: Self.patience) { fake.last.map { Self.sent(to: $0).count == round } == true }
        try #require(asked, "the premise: question \(round) reached the agent", sourceLocation: sourceLocation)
        let process = try #require(fake.last, sourceLocation: sourceLocation)
        process.started()
        process.text(text)
        process.done(text)
        let shown = host.settle(timeout: Self.patience) { host.composer.phase == .choosing && host.composer.chatRound == round }
        try #require(shown, "the premise: the answer is on the screen: \(host.composer.phase)", sourceLocation: sourceLocation)
        try #require(host.session.lastAnswer?.by == .claudeSession, "the premise: the agent answered", sourceLocation: sourceLocation)
        return process
    }

    func leaveAndComeBack() {
        host.send(.blur)
        host.focus()
        host.composer.setInputMode(.english)
    }

    func openTheLastAnswer(sourceLocation: SourceLocation = #_sourceLocation) throws {
        openList()
        try #require(rows.count > 1 && rows[1].hasPrefix("Last "), "the premise, the row of the last answer: \(rows)", sourceLocation: sourceLocation)
        host.press(FakeHost.down)
        host.press(FakeHost.enter)
        try #require(host.composer.isQuestionChat && host.composer.phase == .choosing, "the premise: the answer is open: \(rows)",
                     sourceLocation: sourceLocation)
    }

    func followUp(_ text: String) {
        host.type(text)
        host.press(FakeHost.enter)
    }

    func expectOneConversation(_ process: FakeClaude.Process, holding questions: [Sent], _ note: String = "",
                               sourceLocation: SourceLocation = #_sourceLocation) {
        host.settle(timeout: Self.patience) { fake.processes.count > 1 || Self.sent(to: process).count >= questions.count }
        #expect(fake.processes.count == 1, "\(note): the agent was started \(fake.processes.count) times", sourceLocation: sourceLocation)
        #expect(Self.sent(to: process) == questions, "\(note)", sourceLocation: sourceLocation)
        let toldAgain = fake.processes.flatMap(Self.sent).filter { $0.text.contains("Earlier in this conversation") }
        #expect(toldAgain.isEmpty, "\(note): \(toldAgain)", sourceLocation: sourceLocation)
    }
}
