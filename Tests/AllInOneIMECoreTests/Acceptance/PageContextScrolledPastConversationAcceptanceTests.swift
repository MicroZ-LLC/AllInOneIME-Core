import Foundation
import Testing
@testable import AllInOneIMECore

struct PageContextScrolledPastConversationAcceptanceTests {
    typealias Past = ScrolledPastRig
    typealias Whole = GmailWholeRig
    typealias Mail = PageContextGmailWholeEmailAcceptanceTests

    struct Scrolled: Sendable, CustomTestStringConvertible {
        var holder: GmailThreadRig.Holder
        var shown: Past.StillShown
        var testDescription: String { "\(holder), \(shown.testDescription)" }

        static let all = [GmailThreadRig.Holder.list, .siblings].flatMap { holder in
            Past.StillShown.allCases.map { Scrolled(holder: holder, shown: $0) }
        }

        func page(latest: GmailMail) -> PageNode {
            Past.page(Mail.olderMails + [latest], rowsShown: shown.rawValue, holder: holder)
        }
    }

    @Test(arguments: Scrolled.all, OffScreenNodes.allCases)
    func theLatestMessageGoesInFullAndTheOldestAreCutFirst(_ scrolled: Scrolled, _ nodes: OffScreenNodes) throws {
        let latest = Past.noticeThatFits, what = "\(scrolled), \(nodes)"
        let read = Past.read(scrolled.page(latest: latest), nodes)
        read.expectThread(what)
        let thread = try #require(read.context.thread, "\(what): nothing taken"), found = GmailLines(thread)
        let lacking = latest.pieces.filter { !found.has($0) }.map { String($0.prefix(12)) }
        #expect(lacking.isEmpty, "\(what): the latest message lacks \(lacking):\n\(thread)")
        #expect(found.cut == nil, "\(what): a \"…\" though the latest message fits:\n\(thread)")
        #expect(!found.has("Startone"), "\(what): the oldest message isn't cut first:\n\(thread)")
        let present = Mail.olderMarkers.map(found.has)
        let first = present.firstIndex(of: true) ?? present.count
        #expect(present[first...].allSatisfy { $0 }, "\(what): older parts kept out of order: \(present)")
        read.expectNothing(of: Past.outside, what)
    }

    @Test(arguments: Scrolled.all, OffScreenNodes.allCases)
    func aLatestMessageTooLongKeepsItsStartAndEndBeforeAnyOlderOne(_ scrolled: Scrolled, _ nodes: OffScreenNodes) throws {
        let latest = Past.longNotice, what = "\(scrolled), \(nodes)"
        let read = Past.read(scrolled.page(latest: latest), nodes)
        read.expectThread(what)
        let thread = try #require(read.context.thread, "\(what): nothing taken")
        Mail().expectStartAndEnd(thread, endWhole: 2, what, mail: latest)
        let older = Mail.olderMarkers.filter { thread.contains($0) }
        #expect(older.isEmpty, "\(what): older messages kept before the latest's middle: \(older)")
        read.expectNothing(of: Past.outside, what)
    }

    @Test(arguments: ChatWholeRig.containers, OffScreenNodes.allCases)
    func aChatWithOnlyItsLastMessageInViewKeepsTheNearest(_ container: String, _ nodes: OffScreenNodes) throws {
        let page = Past.framed(ChatWholeRig.page(count: 40, pinned: 39, container: container)), what = "\(container), \(nodes)"
        let read = Past.read(page, nodes)
        read.expectThread(what)
        PageContextWholeReadChatAcceptanceTests().expectNearest(try #require(read.context.thread), count: 40, most: 2000, what)
        #expect(read.context.thread?.contains(ChatWholeRig.marker(30)) == true, "\(what): the messages before the last aren't in it")
        read.expectNothing(of: [PageScopeRig.banner, PageScopeRig.navigation], what)
    }
}
