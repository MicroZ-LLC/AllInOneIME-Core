import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct FrontContextAskRowsChromeAcceptanceTests {
    typealias Rig = AskRowsRig
    typealias Suite = FrontContextAcceptanceTests
    typealias Field = FrontContextAcceptanceTests.Field
    typealias Shell = FrontContextAcceptanceTests.Shell
    typealias Request = AskRowsRig.Request

    static let chrome = "com.google.Chrome"

    static let whatThePostSays = Request("", "这个帖子说了什么", pinyin: "zhegetiezishuoleshenme")

    static let forumTitle = "Weekend ride: where do we meet?"
    static let forumPage = FrontContext(app: "Google Chrome", source: .page(PageContext(
        url: "https://forum.example.com/t/weekend-ride/42", title: forumTitle,
        visible: "\(forumTitle)\nAnn: We meet at the old bridge at 9 (\(Suite.marker)).\nBo: I'll bring coffee.")))
    static let forumChip = "Page: \(forumTitle)"

    static func chromeField(_ told: @escaping (FakeHost) -> Void) async throws -> Field {
        let field = Field(Shell(Self.forumPage), app: Self.chrome, field: told)
        guard case let .engine(engine) = field.host.session.services.levelOne() else {
            try #require(Bool(false), "the session has no engine")
            return field
        }
        let fake = try #require(engine as? FakeEngine, "not the stand-in engine")
        fake.dictionary[Self.whatThePostSays.pinyin ?? ""] = [Self.whatThePostSays.text]
        await field.wait(0.2)
        return field
    }

    @Test func chrome_cantTellFieldOffersTheSecondRowFirstAndReadsThePage() async throws {
        let field = try await Self.chromeField { $0.cannotTellPasswordField = true }
        Self.whatThePostSays.write(field)
        #expect(field.host.composer.draft == "@这个帖子说了什么", "\(field.host.composer.draft)")
        let ready = await field.settle {
            Rig.secondIndex(field) == 0 && field.shell.reads == 1 && Rig.comment(field).contains(Self.forumChip)
        }
        #expect(ready, "after the pause: \(Rig.shown(field)); asked \(field.shell.asks), read \(field.shell.reads)")
        try #require(Rig.everShownSecond(field), "no \"\(Rig.second)\" row: \(Rig.shown(field))")
        #expect(Rig.secondIndex(field) == 0 && Rig.plainIndex(field) == 1, "\(Rig.shown(field))")
        #expect(Rig.highlighted(field) == Rig.second, "highlighted: \(Rig.shown(field))")
        #expect(field.shell.askedFor == [Self.chrome], "asked for: \(field.shell.askedFor)")
        #expect(field.model.requests.isEmpty, "sent before a key: \(Rig.prompts(field))")
        let sent = await field.returnSends()?.prompt
        #expect(sent?.contains(Suite.marker) == true, "the page's text didn't go: \(sent ?? "nothing sent")")
        #expect(sent?.contains("这个帖子说了什么") == true, "the request didn't go: \(sent ?? "nothing sent")")
        await field.wait(0.3)
        #expect(field.model.requests.count == 1, "\(field.model.requests.count) requests")
        #expect(field.shell.asks == 1, "asked \(field.shell.asks) times")
    }

    static let barred = ["a password field", "secure input"]

    @Test(arguments: barred)
    func chrome_privacy_noSecondRowAndTheReaderNeverAsked(barred: String) async throws {
        let field = try await Self.chromeField { host in
            if barred == "a password field" { host.passwordField = true } else { host.cannotTellPasswordField = true }
        }
        if barred == "secure input" { field.secureInput.withLock { $0 = true } }
        Self.whatThePostSays.write(field)
        await field.wait(Rig.quiet)
        #expect(!Rig.everShownSecond(field), "\(barred): \(Rig.shown(field))")
        #expect(field.shell.asks == 0 && field.shell.reads == 0, "\(barred): asked \(field.shell.asks), read \(field.shell.reads)")
        field.press(FakeHost.enter)
        await field.wait(Rig.quiet)
        #expect(field.shell.asks == 0 && field.shell.reads == 0, "\(barred), the key: asked \(field.shell.asks), read \(field.shell.reads)")
        #expect(!Rig.sentTheWindow(field), "\(barred): the page went: \(Rig.prompts(field))")
        #expect(!Rig.everShownSecond(field), "\(barred): \(Rig.shown(field))")
    }
}
