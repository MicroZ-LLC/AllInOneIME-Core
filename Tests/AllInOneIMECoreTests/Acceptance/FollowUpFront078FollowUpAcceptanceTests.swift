import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct FollowUpFront078FollowUpAcceptanceTests {
    typealias Suite = FrontContextAcceptanceTests
    typealias Field = FrontContextAcceptanceTests.Field
    typealias Shell = FrontContextAcceptanceTests.Shell
    typealias Rig = AskRowsRig

    static let notice = "The last message is yours: this is a follow-up"
    static let noticeChinese = "最后一条是你发的：写的是跟进"

    static let earlier = "Ann 10:30 Can we move the \(Suite.marker) review to Friday?"

    struct Case: Sendable, CustomTestStringConvertible {
        var name: String
        var yourName: String
        var messages: [String]
        var followUp: Bool
        var testDescription: String { name }
    }

    static let cases: [Case] = [
        Case(name: "signed with the user's name, then a time", yourName: "Alex Chen, alexc",
             messages: [earlier, "Alex Chen 10:32 sounds good"], followUp: true),
        Case(name: "signed with the second name, in capitals", yourName: "Alex Chen, alexc",
             messages: [earlier, "ALEXC: I'll send the invite"], followUp: true),
        Case(name: "the name set in lower case", yourName: "alex chen",
             messages: [earlier, "Alex Chen 10:32 sounds good"], followUp: true),
        Case(name: "labelled, the latest on the user's side", yourName: "",
             messages: ["them: Can we move the \(Suite.marker) review to Friday?", "me: Friday works for me."], followUp: true),
        Case(name: "the latest someone else's", yourName: "Alex Chen",
             messages: [earlier, "Bo 10:31 Friday works for me."], followUp: false),
        Case(name: "the user's name only in an earlier message", yourName: "Alex Chen",
             messages: ["Alex Chen 10:29 hi all", earlier, "Bo 10:31 Friday works for me."], followUp: false),
        Case(name: "a longer name that begins with the user's", yourName: "Alex",
             messages: [earlier, "Alexander: hi"], followUp: false),
        Case(name: "the user's name inside the latest message", yourName: "Alex Chen",
             messages: [earlier, "Bo 10:31 thanks Alex Chen"], followUp: false),
        Case(name: "labelled, the latest on the other side", yourName: "",
             messages: ["me: Can we move the \(Suite.marker) review to Friday?", "them: Friday works for me."], followUp: false),
        Case(name: "no name and no labels", yourName: "",
             messages: [earlier, "Alex Chen 10:32 sounds good"], followUp: false),
    ]

    static func config(_ yourName: String, uiLanguage: String = "en") -> Config {
        var config = Suite.config()
        config.uiLanguage = uiLanguage
        config.yourName = yourName
        return config
    }

    static func windowOnDraft(_ field: Field) -> Bool {
        if case .front(.ready)? = field.host.composer.attachment { return true }
        return false
    }

    static func reply(_ messages: [String], yourName: String, uiLanguage: String = "en") async throws -> (Field, AppleModelRequest?) {
        let context = FrontContext(app: "Slack", source: .conversation(name: "design-review", messages: messages))
        let field = Field(Shell(context), config: config(yourName, uiLanguage: uiLanguage), app: Suite.slackApp)
        field.pick("reply")
        field.write(pinyin: "zhegezenmehui")
        try #require(field.host.composer.draft == "@reply 这个怎么回", "\(field.host.composer.draft)")
        try #require(await field.settle { windowOnDraft(field) }, "the window wasn't read: \(field.header)")
        let sent = await field.returnSends()
        await field.wait(0.3)
        return (field, sent)
    }

    static func instructed(_ request: AppleModelRequest) -> Bool {
        YourNameAcceptanceTests.texts(request).contains { $0.contains(Prompt.replyFollowUp) }
    }

    static func noted(_ field: Field, _ text: String) -> Bool {
        field.noticesSaid.contains { $0.contains(text) } || Rig.panels(field).contains { Suite.text(of: $0).contains(text) }
            || (field.host.noticeAlone ?? "").contains(text)
    }

    static func everythingShown(_ field: Field) -> String {
        (field.noticesSaid + Rig.panels(field).map(Suite.text(of:))).joined(separator: " | ")
    }

    @Test(arguments: cases)
    func followUpOnlyWhenTheLatestMessageIsTheUsersOwn(one: Case) async throws {
        let (field, sent) = try await Self.reply(one.messages, yourName: one.yourName)
        let request = try #require(sent, "nothing sent: \(field.noticesSaid)")
        #expect(request.prompt.contains(Suite.marker), "the window's text didn't go: \(request.prompt)")
        #expect(Self.instructed(request) == one.followUp,
                "\(one.followUp ? "no" : "a") follow-up instruction: \(YourNameAcceptanceTests.shown(request))")
        #expect(Self.noted(field, Self.notice) == one.followUp,
                "\(one.followUp ? "not noted" : "noted"): \(Self.everythingShown(field))")
    }

    @Test func theNoticeInTheChineseInterface() async throws {
        let (field, sent) = try await Self.reply([Self.earlier, "Alex Chen 10:32 sounds good"], yourName: "Alex Chen", uiLanguage: "zh")
        let request = try #require(sent, "nothing sent: \(field.noticesSaid)")
        #expect(Self.instructed(request), "no follow-up instruction: \(YourNameAcceptanceTests.shown(request))")
        #expect(Self.noted(field, Self.noticeChinese), "not noted in Chinese: \(Self.everythingShown(field))")
        #expect(!Self.noted(field, Self.notice), "noted in English in the Chinese interface: \(Self.everythingShown(field))")
    }
}
