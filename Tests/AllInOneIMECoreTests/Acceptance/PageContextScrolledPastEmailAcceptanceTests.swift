import Foundation
import Testing
@testable import AllInOneIMECore

struct PageContextScrolledPastEmailAcceptanceTests {
    typealias Past = ScrolledPastRig
    typealias Whole = GmailWholeRig

    func expectStartAndEnd(_ read: ScrolledPastRead, _ email: Past.Email, _ what: String) throws {
        read.expectThread(what)
        let check = PageContextGmailWholeEmailAcceptanceTests()
        check.expectStartAndEnd(try #require(read.context.thread, "\(what): nothing taken"), endWhole: 2, what, mail: email.mail)
        let onDevice = Whole.front(read.context, limit: Whole.onDevice)
        #expect(onDevice.count <= Whole.onDevice, "\(what): \(onDevice.count) characters on the device")
        check.expectStartAndEnd(onDevice, endWhole: 1, "\(what), on the device", mail: email.mail)
        read.expectNothing(of: Past.outside, what)
    }

    @Test(arguments: Past.emails, OffScreenNodes.allCases)
    func withOnlyTheFooterInViewTheEmailGoesFromItsStart(_ email: Past.Email, _ nodes: OffScreenNodes) throws {
        let page = email.page(Past.StillShown.footerOnly.rawValue)
        try expectStartAndEnd(Past.read(page, nodes), email, "\(email.name), \(nodes)")
    }

    @Test(arguments: Past.emails, OffScreenNodes.allCases)
    func withNothingOfItInViewTheEmailGoesFromItsStart(_ email: Past.Email, _ nodes: OffScreenNodes) throws {
        let page = email.page(Past.StillShown.nothing.rawValue)
        try expectStartAndEnd(Past.read(page, nodes), email, "\(email.name), \(nodes)")
    }

    @Test(arguments: Past.emails, OffScreenNodes.allCases)
    func withMoreOfItInViewTheEmailGoesFromItsStart(_ email: Past.Email, _ nodes: OffScreenNodes) throws {
        try expectStartAndEnd(Past.read(email.page(3), nodes), email, "\(email.name), \(nodes)")
    }

    @Test(arguments: OffScreenNodes.allCases)
    func aConversationBesideTheInboxScrolledPastGoesWithoutTheInbox(_ nodes: OffScreenNodes) throws {
        typealias Rig = PageScopeRig
        let away = PageColumn.pinned(x: 900)
        let page = Past.framed(Rig.mailApp(conversation: { shown in
            Rig.conversation(away, form: { _ in Rig.replyForm(shown) })
        }))
        let read = Past.read(page, nodes)
        read.expectThread("\(nodes)")
        let thread = try #require(read.context.thread)
        let lacking = (1...4).map(Rig.body).filter { !thread.contains($0) }
        #expect(lacking.isEmpty && thread.contains(Rig.draft), "\(nodes): \(lacking) not sent:\n\(thread)")
        read.expectNothing(of: Rig.notTheThread, "\(nodes)")
    }
}
