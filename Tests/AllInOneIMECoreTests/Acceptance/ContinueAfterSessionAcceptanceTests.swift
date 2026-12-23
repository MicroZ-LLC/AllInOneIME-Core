import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct ContinueAfterSessionAcceptanceTests {
    typealias Destination = ChatHandoff.Destination
    typealias Maker = ContinueByMakerAcceptanceTests
    typealias Button = ContinueButtonAcceptanceTests
    typealias Own = ContinueWithInstalledAIAcceptanceTests
    typealias Mac = Own.Mac
    typealias MacCase = Own.MacCase
    typealias Rig = Own.Rig

    @Test(arguments: SessionAgent.allCases, [Destination.geminiCLI, .copy])
    func aSessionsAnswerGoesOnInItWithTheCloudAsTheProvider(agent: SessionAgent, else other: Destination) throws {
        let setup = Maker.Setup(provider: .hosted, session: agent, programs: Own.everyCLI, apps: Own.everyApp, agent: .gemini)
        let c = try Maker.conversation(setup)
        c.providerContinue = other
        #expect(c.continueTarget == .claudeSession, "\(String(describing: c.continueTarget))")
        Maker.expectButton(on: c, setup, naming: agent.shortName)
        #expect(Maker.handedOver(c.handOff(digit: 0)) == [agent == .kiro ? "agent kiro" : "session"])
    }

    @Test func claudeCodesSessionAnsweredWithTheCloudAsTheProvider() async throws {
        try await withInterfaceLanguage("en") {
            let rig = try Rig(Own.cloud, Mac(programs: Own.everyCLI, agent: .gemini), session: .claude)
            rig.ask("where is the pier")
            rig.host.settle { rig.fake.last?.messages.isEmpty == false }
            let process = try #require(rig.fake.last, "the premise: Claude Code was asked")
            process.started()
            process.text(Own.said)
            process.done(Own.said)
            try #require(rig.answered(by: .claudeSession), "the premise: the session answered")
            Own.expectButton(rig, says: "Claude")
            #expect(rig.click().went.isEmpty)
            rig.host.settle { rig.resumed.withLock { !$0.isEmpty } }
            #expect(rig.resumed.withLock { $0.count } == 1, "the session was not resumed")
        }
    }

    static let failedCases = [
        MacCase(name: "@agent's Gemini CLI", mac: Mac(programs: ["gemini", "codex"], agent: .gemini), says: "Gemini CLI", goes: "run gemini"),
        MacCase(name: "no @agent: Codex", mac: Mac(programs: ["gemini", "codex"]), says: "Codex", goes: "run codex"),
        MacCase(name: "only the ChatGPT app", mac: Mac(apps: [Own.chatGPTApp]), says: "ChatGPT", goes: "open https://chatgpt.com/"),
        MacCase(name: "none is here", mac: Mac(), says: nil, goes: "copy"),
        MacCase(name: "the user's order", mac: Mac(programs: ["codex"], order: [.chatgpt, .copy]), says: "ChatGPT",
                goes: "open https://chatgpt.com/"),
        MacCase(name: "the user's order has only what is not here", mac: Mac(programs: ["codex"], order: [.claudeCode, .kiroCLI]), says: nil,
                goes: "copy"),
    ]

    @Test(arguments: [SessionAgent.claude, .kiro], failedCases)
    func theCloudAnsweredForASessionThatCouldNot(agent: SessionAgent, item: MacCase) async throws {
        try await withInterfaceLanguage("en") {
            let rig = try Rig(Own.cloud, item.mac, session: agent)
            rig.fake.missing = true
            rig.ask("where is the pier")
            try #require(rig.answered(), "the premise: the Cloud answered, \(String(describing: rig.host.session.lastAnswer?.by))")
            let shown = rig.host.composer.handoffShown
            #expect(!shown.contains { [.claudeSession, .claudeCode, .kiroCLI].contains($0) } && !shown.isEmpty, "\(shown)")
            Own.expectButton(rig, says: item.says)
            Own.expectClick(rig, goes: item.goes, asked: "where is the pier")
        }
    }

    struct WindowCase: Sendable, CustomTestStringConvertible {
        var agent: SessionAgent
        var mac: Mac
        var says: String
        var goes: String
        var testDescription: String { "\(agent.shortName), CLIs \(mac.programs.sorted()), apps \(mac.apps.sorted()) → \(goes)" }
    }

    static let windowCases = [
        WindowCase(agent: .codex, mac: Mac(programs: Own.everyCLI, apps: Own.everyApp), says: "Codex", goes: "run codex"),
        WindowCase(agent: .codex, mac: Mac(programs: ["claude", "gemini"], apps: Own.everyApp), says: "Codex", goes: "open codex://threads/new"),
        WindowCase(agent: .codex, mac: Mac(programs: ["claude"], apps: [Own.claudeApp]), says: "ChatGPT", goes: "open https://chatgpt.com/"),
        WindowCase(agent: .codex, mac: Mac(), says: "ChatGPT", goes: "open https://chatgpt.com/"),
        WindowCase(agent: .codex, mac: Mac(programs: ["claude", "codex"], order: [.claudeCode, .copy]), says: "Codex", goes: "run codex"),
        WindowCase(agent: .antigravity, mac: Mac(programs: Own.everyCLI, apps: Own.everyApp), says: "Gemini CLI", goes: "run gemini"),
        WindowCase(agent: .antigravity, mac: Mac(programs: ["claude", "codex"], apps: Own.everyApp), says: "Gemini",
                   goes: "copy, open https://gemini.google.com/app"),
        WindowCase(agent: .antigravity, mac: Mac(), says: "Gemini", goes: "copy, open https://gemini.google.com/app"),
        WindowCase(agent: .claude, mac: Mac(programs: Own.everyCLI, apps: Own.everyApp, agent: .gemini), says: "Claude Code", goes: "run claude"),
        WindowCase(agent: .kiro, mac: Mac(programs: Own.everyCLI, apps: Own.everyApp), says: "Kiro CLI", goes: "run kiro-cli"),
    ]

    @Test(arguments: windowCases)
    func askedWithTheWindowItGoesOnAfreshWithTheSessionsMaker(item: WindowCase) async throws {
        try await withInterfaceLanguage("en") {
            for model in [Own.cloud, Own.Model(name: "Claude API", provider: .anthropic)] {
                let rig = try Rig(model, item.mac, session: item.agent)
                rig.host.send(.configChanged)
                try #require(rig.host.composer.questionSession, "the premise: a session answers")
                try Button.askAboutTheWindow(rig.host.composer)
                Own.expectButton(rig, says: item.says, model.name, panel: false)
                Own.expectClick(rig, goes: item.goes, asked: "summarize this page")
            }
        }
    }

    @Test func askedWithTheWindowTheButtonFollowsWhatIsInstalled() async throws {
        try await withInterfaceLanguage("en") {
            let rig = try Rig(Own.cloud, Mac(), session: .codex)
            rig.host.send(.configChanged)
            try Button.askAboutTheWindow(rig.host.composer)
            Own.expectButton(rig, says: "ChatGPT", "no Codex", panel: false)
            rig.applied(programs: ["claude", "codex"])
            Own.expectButton(rig, says: "Codex", "Codex installed", panel: false)
            rig.applied(programs: ["claude"])
            Own.expectButton(rig, says: "ChatGPT", "Codex removed", panel: false)
        }
    }
}
