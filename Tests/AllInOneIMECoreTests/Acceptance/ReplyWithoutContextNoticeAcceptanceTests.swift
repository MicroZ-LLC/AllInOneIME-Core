import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct ReplyWithoutContextNoticeAcceptanceTests {
    static let languages = ["en", "zh-Hans"]

    static func words(_ language: String) -> InterfaceWords { InterfaceWords(language: language) }

    static func draft(_ language: String, selection: String? = nil) -> Composer {
        let picked = selection.map { Composer.Selection(text: $0, range: 0..<($0 as NSString).length) }
        let composer = ReplyTests().draft("reply", selection: picked)
        composer.messages = .make(language: language)
        return composer
    }

    static func start(_ composer: Composer, typing text: String = "got it, thank you") throws -> [Composer.Effect] {
        ReplyTests().type(text, composer)
        let effects = composer.handleKeyDown(enterKey).effects
        let started = effects.contains { if case .startCommand(.reply, _, _) = $0 { true } else { false } }
        try #require(started, "nothing started: \(effects)")
        return effects
    }

    static func tells(_ effects: [Composer.Effect], _ language: String) -> Bool {
        effects.contains(.notice(FrontContext.repliesWithoutContext(words(language))))
    }

    @Test func theNoticeIsInTheInterfaceLanguageAndNamesNoTag() {
        let said = Self.languages.map { FrontContext.repliesWithoutContext(Self.words($0)) }
        #expect(said.allSatisfy { !$0.isEmpty && !$0.contains("<") } && Set(said).count == said.count, "\(said)")
    }

    @Test(arguments: languages)
    func anIntentAloneSaysNoConversationWasRead(_ language: String) throws {
        let effects = try Self.start(Self.draft(language))
        #expect(Self.tells(effects, language), "\(effects)")
    }

    @Test(arguments: languages)
    func aSelectionSaysNothingOfIt(_ language: String) throws {
        let effects = try Self.start(Self.draft(language, selection: "Lunch at noon?"))
        #expect(!Self.tells(effects, language), "\(effects)")
    }

    @Test(arguments: languages)
    func aCopiedMessageOrAScreenshotSaysNothingOfIt(_ language: String) throws {
        let copied = Self.draft(language), screenshot = Self.draft(language)
        ReplyTests().paste(.text("Lunch at noon?"), copied)
        _ = ReplyTests().screenshot(["Lunch at noon?"], screenshot)
        for composer in [copied, screenshot] {
            let effects = try Self.start(composer)
            #expect(!Self.tells(effects, language), "\(effects)")
        }
    }

    @Test(arguments: languages)
    func textInTheFieldSaysNothingOfIt(_ language: String) throws {
        let composer = Self.draft(language)
        composer.readFieldText = { FieldText(before: "Hi Ann,", after: "") }
        let effects = try Self.start(composer)
        #expect(!Self.tells(effects, language), "\(effects)")
    }

    @Test func theWindowReadOrNotDecidesTheNoticeInThePanel() async throws {
        typealias Rig = ReplyFixRig
        try await Features.$frontContextInTests.withValue(true) {
            for (window, told) in [(nil, true), (Rig.Suite.window, false)] as [(FrontContext?, Bool)] {
                let field = Rig.Field(Rig.Shell(window), english: true)
                Rig.write(.englishWords, in: field)
                try #require(await Rig.returnAndAgain(field), "nothing was sent")
                await field.wait(Rig.quiet)
                #expect(Rig.sentTheWindow(field) == !told, "the premise: \(Rig.prompts(field))")
                try Self.expectNotice(in: Rig.noticesTold(field), told: told, "a window: \(window != nil)")
            }
        }
    }

    @Test func aPageReadSaysNothingOfIt() async throws {
        typealias Off = FrontContextOffAcceptanceTests
        try await Features.$frontContextInTests.withValue(false) {
            let field = Off.ChromeField(page: Off.article)
            let sent = try #require(await field.replyRequest(), "nothing was sent")
            #expect(sent.contains(Off.Suite.marker), "the premise: the page didn't go: \(sent)")
            try Self.expectNotice(in: Self.notices(field.host), told: false, "a page")
        }
    }

    static func notices(_ host: FakeHost) -> [String] {
        host.outputs.compactMap { output in
            switch output {
            case let .notice(text): text
            case let .panel(model?): FrontContextAcceptanceTests.text(of: model)
            default: nil
            }
        } + [host.session.notice ?? ""]
    }

    static func expectNotice(in told: [String], told expected: Bool, _ what: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let notice = FrontContext.repliesWithoutContext(words("en"))
        #expect(told.contains { $0.contains(notice) } == expected, "\(what): \(told.filter { !$0.isEmpty })", sourceLocation: sourceLocation)
    }
}
