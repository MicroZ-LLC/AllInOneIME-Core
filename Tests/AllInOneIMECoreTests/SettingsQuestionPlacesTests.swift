@testable import AllInOneIMECore
import Foundation
import Testing

@Suite struct SettingsQuestionPlacesTests {
    private func service(_ json: String, installed: Set<AgentKind>?) throws -> SettingsService {
        let folder = TestScratch.temporary("question-places-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("config.json")
        try Data(json.utf8).write(to: url)
        let service = SettingsService(store: SettingsStore(configURL: url), platform: .windows, secrets: .inMemory())
        if let installed { service.agentInstalled = { kind, _ in installed.contains(kind) } }
        return service
    }

    private func values(_ field: SettingsDocument.Field?) -> [String] {
        guard case let .array(values)? = field?.value else { return [] }
        return values.compactMap { value in
            if case let .string(text) = value { text } else { nil }
        }
    }

    @Test func onlyWhatIsThereIsListedAndTheRestCanBeAdded() throws {
        let service = try service("{}", installed: [.claude])
        let field = try #require(service.document().field("questionContinueIn"))
        #expect(values(field) == ["agent", "claudeWeb", "chatgpt", "copy"])
        #expect(field.choices?.map(\.value) == ["agent", "claudeWeb", "chatgpt", "gemini", "copy"].map(AIConfig.JSONValue.string))
        #expect(field.ordered == true && field.minCount == 1)
    }

    @Test func whatIsNotInstalledStaysInTheFileThroughAnEdit() throws {
        let service = try service(#"{"questionContinueIn": ["kiroCLI", "chatgpt", "copy"]}"#, installed: [])
        #expect(values(service.document().field("questionContinueIn")) == ["chatgpt", "copy"])
        _ = try service.set("questionContinueIn", to: .array([.string("copy"), .string("gemini")])).get()
        #expect(values(service.document().field("questionContinueIn")) == ["copy", "gemini"])
        #expect(service.store.config.questionContinueIn == [.kiroCLI, .copy, .gemini])
    }

    @Test func aHostThatCannotTellHasNoSuchSetting() throws {
        #expect(try service("{}", installed: nil).document().field("questionContinueIn") == nil)
    }
}

@Suite struct ContinuePlacesTests {
    private func composer(_ edit: (inout Config) -> Void, programs: Set<String> = [], apps: Set<String> = []) -> Composer {
        var config = Config.default
        edit(&config)
        let composer = Composer(engine: nil)
        let installed = InstalledAgents(
            agent: { kind, custom in kind.program(custom: custom).map(programs.contains) ?? false }, app: apps.contains)
        composer.offerPlaces(config, sessions: [.claude, .codex], installed: installed)
        return composer
    }

    @Test func anAPIKeysAnswerGoesOnWithWhoeverMadeTheModel() {
        #expect(composer { $0.ai = .provider(.anthropic) }.providerContinue == .claudeWeb)
        #expect(composer({ $0.ai = .provider(.anthropic) }, programs: ["claude"]).providerContinue == .claudeCode)
        #expect(composer({ $0.ai = .provider(.anthropic) }, apps: [ChatHandoff.claudeAppID]).providerContinue == .claudeApp)
    }

    @Test func aSubscriptionsAnswerGoesOnInItsOwnCLI() {
        let claude = composer({ $0.ai = .cli(.claude) }, programs: ["claude"])
        #expect(claude.questionSession && claude.handoffChoices.first == .claudeSession)
    }
}

@Suite struct LongLinkTests {
    @Test func aLinkTooLongForThePlatformOpensThePageWithTheWordsOnTheClipboard() {
        let words = String(repeating: "a", count: 3000)
        #expect(ChatHandoff.action(.claudeWeb, prompt: words, copied: "") == .open(URL(string: "https://claude.ai/new?q=" + words)!, clipboard: nil))
        #expect(
            ChatHandoff.action(.claudeWeb, prompt: words, copied: "", longest: 2081)
                == .open(URL(string: "https://claude.ai/new")!, clipboard: words))
    }
}
