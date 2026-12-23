import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

enum ReplyCodeNotRunNoticeRig {
    typealias Notice = ReplyWithoutContextNoticeAcceptanceTests

    static let pastedCode = ["agree @py「print(1)」", "agree @js「1+1」"]
    static let pastedWords = "agree with them"

    static func composer(_ language: String, pasting text: String, commands: [Command] = Command.catalog([CommandExamples.python]),
                         selection: String? = nil) throws -> Composer {
        let composer = Composer(engine: FakeEngine(), actionKey: .enter)
        composer.commands = commands
        composer.inputLanguages = [.chinese, .english]
        composer.setInputMode(.english)
        composer.messages = .make(language: language)
        if let selection { composer.readSelection = { Composer.Selection(text: selection, range: 0..<(selection as NSString).length) } }
        _ = composer.handleKeyDown(FakeHost.at)
        ReplyTests().paste(.text("reply " + text), composer)
        try #require(composer.draftCommand == .reply && composer.attachment == nil, "the premise: \(composer.draft)")
        return composer
    }

    static func config() -> Config {
        var config = FrontContextAcceptanceTests.config()
        config.customCommands.append(CommandExamples.python)
        return config
    }

    static func paste(_ text: String, into host: FakeHost) throws {
        host.type("@")
        host.clipboard = .text("reply " + text)
        host.press(FakeHost.controlV)
        try #require(host.composer.draftCommand == .reply && host.composer.draft.hasSuffix(text), "the premise: \(host.composer.draft)")
    }

    static func isAnswered(_ host: FakeHost) -> Bool {
        switch host.composer.phase {
        case .choosing, .failed: true
        default: false
        }
    }

    static func expectOnlyCodeNotRun(_ host: FakeHost, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let codeNotRun = host.composer.messages.codeNotRun
        #expect(host.session.notice == codeNotRun, "the notice that stays", sourceLocation: sourceLocation)
        try Notice.expectNotice(in: Notice.notices(host), told: false, "code left as text", sourceLocation: sourceLocation)
    }

    static func expectOnlyNoConversation(_ host: FakeHost, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let codeNotRun = host.composer.messages.codeNotRun
        #expect(host.session.notice == (try ReplyWithoutContextWords.notice("en")), "the notice that stays", sourceLocation: sourceLocation)
        #expect(!Notice.notices(host).contains { $0.contains(codeNotRun) }, "no code was pasted", sourceLocation: sourceLocation)
    }
}
