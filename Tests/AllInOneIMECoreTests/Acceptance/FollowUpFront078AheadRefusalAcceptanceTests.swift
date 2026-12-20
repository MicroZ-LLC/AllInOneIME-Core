import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct FollowUpFront078AheadRefusalAcceptanceTests {
    typealias Suite = FrontContextAcceptanceTests
    typealias Rig = AskRowsRig

    static let chrome = "com.google.Chrome"
    static let pageWord = "quorvexpageword"

    final class Page: Sendable {
        let wakes = Locked(initialState: 0)
        let readers = Locked(initialState: 0)
        let reads = Locked(initialState: 0)

        var source: PageSource {
            let (wakes, readers, reads) = (wakes, readers, reads)
            return PageSource(wake: { wakes.withLock { $0 += 1 } }, release: {}, reader: {
                readers.withLock { $0 += 1 }
                return { @Sendable in
                    reads.withLock { $0 += 1 }
                    return PageContext(url: "https://forum.example.com/t/42", title: "Weekend ride",
                                       visible: "Ann: We meet at the old bridge (\(FollowUpFront078AheadRefusalAcceptanceTests.pageWord)).")
                }
            })
        }

        var used: String {
            "woken \(wakes.withLock { $0 }), readers \(readers.withLock { $0 }), read \(reads.withLock { $0 })"
        }

        var untouched: Bool { wakes.withLock { $0 } == 0 && readers.withLock { $0 } == 0 && reads.withLock { $0 } == 0 }
    }

    @Test(arguments: [true, false])
    func refusedReadAheadKeepsReplyOffThePageInTheSameDraft(cannotTell: Bool) async throws {
        let shell = Suite.Shell(nil)
        let page = Page()
        let field = Suite.Field(shell, app: Self.chrome) { host in
            host.cannotTellPasswordField = cannotTell
            host.session.services.frontContext = { app in
                let read = shell.reader(for: app)
                return { @Sendable in
                    _ = read?()
                    throw FrontContextRefusal.privateField
                }
            }
            host.session.services.page = { _ in page.source }
        }
        field.type("@")
        field.write(pinyin: "zongjiezhege")
        try #require(field.host.composer.draft == "@总结这个", "\(field.host.composer.draft)")
        try #require(await field.settle { shell.reads == 1 }, "the read ahead never ran: \(Rig.shown(field))")
        await field.wait(Rig.quiet)
        for _ in 0..<4 { field.press(backspaceKey) }
        try #require(field.host.composer.draft == "@", "\(field.host.composer.draft)")
        field.type("reply")
        field.press(FakeHost.tab)
        try #require(field.host.composer.draft == "@reply ", "\(field.host.composer.draft)")
        #expect(!field.host.composer.replyTakesPage, "@reply would take the page after the refusal")
        #expect(page.untouched, "the page was used once @reply was picked: \(page.used)")
        field.press(FakeHost.enter)
        await field.wait(Rig.quiet)
        #expect(!field.host.composer.replyTakesPage, "@reply would take the page after the refusal (after ⏎)")
        #expect(page.untouched, "the page was used after ⏎: \(page.used)")
        #expect(!Rig.prompts(field).contains { $0.contains(Self.pageWord) }, "the page went: \(Rig.prompts(field))")
    }
}
