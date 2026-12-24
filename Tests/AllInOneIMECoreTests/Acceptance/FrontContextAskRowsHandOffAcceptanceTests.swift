import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct FrontContextAskRowsHandOffAcceptanceTests {
    typealias Rig = AskRowsRig
    typealias Suite = FrontContextAcceptanceTests
    typealias Field = FrontContextAcceptanceTests.Field
    typealias Shell = FrontContextAcceptanceTests.Shell
    typealias Request = AskRowsRig.Request

    static let answer = "OK"
    static let commandReturn = KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .command)

    static let title = "Pellucid Larder"
    static let lines = ["Quinsy barrow \(Suite.marker)", "Vellum tarragon 0417", "Moss ferrule hatch"]
    static let window = FrontContext(app: "Notes", source: .window(title: title, lines: lines))
    static let windowWords = ([title] + lines).flatMap { $0.split(separator: " ").map(String.init) }

    struct Target: Sendable, CustomTestStringConvertible {
        var destination: ChatHandoff.Destination
        var name: String
        var testDescription: String { name }
    }

    static let targets = [
        Target(destination: .copy, name: "copy the conversation"),
        Target(destination: .claudeWeb, name: "Claude on the web"),
        Target(destination: .chatgpt, name: "ChatGPT"),
        Target(destination: .gemini, name: "Gemini on the web"),
        Target(destination: .claudeCode, name: "Claude Code in Terminal"),
        Target(destination: .geminiCLI, name: "Gemini CLI in Terminal"),
    ]

    static func field() -> (Field, Locked<[String]>) {
        var config = Suite.config()
        config.questionContinueIn = targets.map(\.destination)
        let started = Locked<[String]>(initialState: [])
        let field = Field(Shell(window), config: config) { host in
            host.session.services.agentInstalled = { _, _ in true }
            host.session.services.continueInAgent = { _, prompt in started.withLock { $0.append(prompt) } }
        }
        return (field, started)
    }

    static func answered(_ field: Field, rounds: Int) -> Bool {
        let composer = field.host.composer
        return composer.isQuestionChat && composer.phase == .choosing && composer.chatRounds.count == rounds
            && composer.chatRounds.allSatisfy { $0.answer.contains(answer) }
    }

    static func handed(_ field: Field, _ started: Locked<[String]>, copied: Int, opened: Int) -> [String] {
        let links = field.host.opened.dropFirst(opened).map { link in
            URLComponents(string: link)?.queryItems?.first { $0.name == "q" }?.value ?? link
        }
        return Array(field.host.copied.dropFirst(copied)) + links + started.withLock { $0 }
    }

    @Test(arguments: ["", "question"], targets)
    func r10_11_theHandOffCarriesTheQuestionsAnswersAndTheFirstSentWindowOnce(command: String, target: Target) async throws {
        let (field, started) = Self.field()
        Request(command, "总结这个", pinyin: "zongjiezhege").write(field)
        try #require(Rig.secondIndex(field) != nil, "no \"\(Rig.second)\" row: \(Rig.shown(field))")
        try #require(await field.settle { Rig.secondIndex(field) == 0 && field.shell.reads == 1 && Rig.comment(field).contains(Rig.windowChip) },
                     "read \(field.shell.reads): \(Rig.shown(field))")
        try #require(Rig.highlighted(field) == Rig.second, "\(Rig.shown(field))")
        field.press(FakeHost.enter)
        try #require(await field.settle { Self.answered(field, rounds: 1) }, "no answer in: \(Rig.shown(field))")
        try #require(Rig.sentTheWindow(field), "the second row sent without the window: \(Rig.prompts(field))")
        field.write(pinyin: "zongjiexia")
        field.press(FakeHost.enter)
        try #require(await field.settle { Self.answered(field, rounds: 2) }, "the next question wasn't asked: \(Rig.prompts(field))")

        let (copied, opened) = (field.host.copied.count, field.host.opened.count)
        field.press(Self.commandReturn)
        try #require(field.host.composer.showsHandoff, "⌘⏎ showed nowhere to go on: \(Rig.shown(field))")
        let place = try #require(field.host.composer.handoffChoices.firstIndex(of: target.destination),
                                 "not offered: \(field.host.composer.handoffChoices)")
        field.host.send(.handoff(place + 1))
        #expect(await field.settle { !Self.handed(field, started, copied: copied, opened: opened).isEmpty }, "nothing handed over")
        let text = Self.handed(field, started, copied: copied, opened: opened).joined(separator: "\n")
        #expect(text.contains("总结这个") && text.contains("总结下"), "the questions aren't both there: \(text)")
        #expect(text.components(separatedBy: Self.answer).count - 1 >= 2, "the answers aren't both there: \(text)")
        #expect(text.contains("**Context (Notes: window text):**"), "no Context block: \(text)")
        let once = ([Self.title] + Self.lines).filter { text.components(separatedBy: $0).count - 1 != 1 }
        #expect(once.isEmpty, "not the window's title and each line exactly once: \(once); \(text)")
        #expect(!text.contains("front_window"), "more than the first-sent text: \(text)")
        #expect(field.shell.reads == 1, "the window was read again: \(field.shell.reads)")
    }
}
