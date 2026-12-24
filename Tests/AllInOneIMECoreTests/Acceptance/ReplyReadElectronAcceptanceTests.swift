import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

enum ReplyFixRig {
    typealias Suite = FrontContextAcceptanceTests
    typealias Field = FrontContextAcceptanceTests.Field
    typealias Shell = FrontContextAcceptanceTests.Shell

    static let slack = Suite.slackApp
    static let chrome = "com.google.Chrome"
    static let editor = Suite.editor
    static let quiet: TimeInterval = 0.8

    struct Typed: Sendable, CustomTestStringConvertible {
        var english: Bool
        var text: String
        var pinyin: String?
        var testDescription: String { text }

        static let englishWords = Typed(english: true, text: "decline politely", pinyin: nil)
        static let chineseWords = Typed(english: false, text: "这个怎么回", pinyin: "zhegezenmehui")
        static let both = [englishWords, chineseWords]
    }

    static func write(_ typed: Typed, in field: Field) {
        field.pick("reply")
        if let pinyin = typed.pinyin {
            field.write(pinyin: pinyin)
        } else {
            field.type(typed.text)
        }
    }

    static func chipUp(_ field: Field) -> Bool {
        if case .front(.ready)? = field.host.composer.attachment { return true }
        return false
    }

    static func prompts(_ field: Field) -> [String] { field.model.requests.map(\.prompt) }

    static func sentTheWindow(_ field: Field) -> Bool { prompts(field).contains { $0.contains(Suite.marker) } }

    @discardableResult
    static func returnAndAgain(_ field: Field, timeout: TimeInterval = Suite.patience) async -> Bool {
        field.press(FakeHost.enter)
        await field.settle(quiet) { !field.model.requests.isEmpty }
        if field.model.requests.isEmpty, !field.host.composer.draft.isEmpty { field.press(FakeHost.enter) }
        return await field.settle(timeout) { !field.model.requests.isEmpty }
    }

    static func noticesTold(_ field: Field) -> [String] {
        let outputs = field.host.outputs.flatMap { output -> [String] in
            switch output {
            case let .notice(text): return [text]
            case let .panel(model?): return [model.detail ?? "", Suite.text(of: model)]
            default: return []
            }
        }
        return outputs + field.noticesSaid + [field.host.noticeAlone ?? "", field.host.session.notice ?? ""]
    }
}

@Suite(.serialized, FrontContextOn())
struct ReplyReadElectronAcceptanceTests {
    typealias Rig = ReplyFixRig

    private func slackField(_ shell: Rig.Shell, english: Bool, wakes: Bool = true, app: String = Rig.slack,
                            reader: ((Rig.Shell) -> (String?) -> (@Sendable () throws -> FrontContext?)?)? = nil) -> Rig.Field {
        Rig.Field(shell, app: app, english: english) { host in
            host.cannotTellPasswordField = true
            host.session.services.frontContextAllowed = { true }
            host.session.services.wakesTree = { wakes && $0 == Rig.slack }
            if let reader { host.session.services.frontContext = reader(shell) }
        }
    }

    private static func refusesPassword(_ shell: Rig.Shell) -> (String?) -> (@Sendable () throws -> FrontContext?)? {
        { app in
            let read = shell.reader(for: app)
            return { @Sendable in
                _ = read?()
                throw FrontContextRefusal.passwordField
            }
        }
    }

    @Test(arguments: Rig.Typed.both)
    func passwordUnknownStillReadsTheConversation(typed: Rig.Typed) async throws {
        let shell = Rig.Shell(Rig.Suite.conversation)
        let field = slackField(shell, english: typed.english)
        Rig.write(typed, in: field)
        #expect(field.host.composer.draft == "@reply " + typed.text, "\(field.host.composer.draft)")
        #expect(field.host.session.passwordField == .unknown, "the password check: \(String(describing: field.host.session.passwordField))")
        #expect(field.host.session.secureInputActive() == false)
        field.press(FakeHost.enter)
        var chipSeen = false
        await field.settle {
            if Rig.chipUp(field) { chipSeen = true }
            return chipSeen || !field.model.requests.isEmpty
        }
        #expect(shell.reads == 1, "the window was read \(shell.reads) times (asked \(shell.asks))")
        #expect(shell.askedFor.allSatisfy { $0 == Rig.slack }, "\(shell.askedFor)")
        let sentBeforeChip = !chipSeen && !field.model.requests.isEmpty
        #expect(!sentBeforeChip || !Rig.sentTheWindow(field), "the window went before its chip showed: \(Rig.prompts(field))")
        #expect(chipSeen || Rig.chipUp(field), "no chip: attachment \(String(describing: field.host.composer.attachment))")
        if field.model.requests.isEmpty { field.press(FakeHost.enter) }
        await field.settle { !field.model.requests.isEmpty }
        let sent = Rig.prompts(field).first ?? ""
        #expect(sent.contains(Rig.Suite.marker), "the conversation didn't go: \(sent.isEmpty ? "nothing sent" : sent)")
        #expect(sent.contains(typed.text), "the typed words didn't go: \(sent)")
        await field.wait(0.3)
        #expect(field.model.requests.count == 1, "\(field.model.requests.count) requests")
    }

    @Test(arguments: Rig.Typed.both)
    func passwordFieldToldByTheReadSendsNothingOfTheWindow(typed: Rig.Typed) async {
        let shell = Rig.Shell(Rig.Suite.conversation)
        let field = slackField(shell, english: typed.english, reader: Self.refusesPassword(_:))
        Rig.write(typed, in: field)
        field.press(FakeHost.enter)
        await field.settle { shell.reads == 1 }
        await field.wait(Rig.quiet)
        if field.model.requests.isEmpty, !field.host.composer.draft.isEmpty { field.press(FakeHost.enter) }
        await field.wait(Rig.quiet)
        #expect(shell.reads == 1, "the window was read \(shell.reads) times: the read itself tells the field")
        #expect(!Rig.sentTheWindow(field), "the window went from a password field: \(Rig.prompts(field))")
        #expect(!Rig.chipUp(field), "a chip from a password field: \(String(describing: field.host.composer.attachment))")
    }

    @Test func treeNotWokenNeverReads() async {
        let shell = Rig.Shell(Rig.Suite.conversation)
        let field = slackField(shell, english: true, wakes: false)
        Rig.write(.englishWords, in: field)
        await Rig.returnAndAgain(field, timeout: Rig.quiet)
        await field.wait(Rig.quiet)
        #expect(shell.asks == 0 && shell.reads == 0, "asked \(shell.asks), read \(shell.reads)")
        #expect(!Rig.sentTheWindow(field), "\(Rig.prompts(field))")
    }

    @Test func ordinaryAppNeverReads() async {
        let shell = Rig.Shell(Rig.Suite.conversation)
        let field = slackField(shell, english: true, app: Rig.editor)
        Rig.write(.englishWords, in: field)
        await Rig.returnAndAgain(field, timeout: Rig.quiet)
        await field.wait(Rig.quiet)
        #expect(shell.asks == 0 && shell.reads == 0, "asked \(shell.asks), read \(shell.reads)")
        #expect(!Rig.sentTheWindow(field), "\(Rig.prompts(field))")
    }
}
