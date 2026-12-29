import Foundation
import Testing
@testable import AllInOneIMECore

struct ClipboardUnreadCopiesTests {
    func item(_ number: Int) -> ClipboardHistoryItem {
        ClipboardHistoryItem(text: "text \(number)", copiedAt: ClipboardStoreTests.start + Double(number))
    }

    @Test func whatNoLongerFitsIsNotRemembered() {
        var copies = ClipboardUnreadCopies()
        for number in 1...4 { copies.leave(atMost: 5 - number, without: item(number)) }
        #expect(copies.steps.count == 4)
        for number in 5...100 { copies.leave(atMost: 0, without: item(number)) }
        #expect(copies.steps.count == 1 && copies.steps[0].without == nil)
        copies.leave(atMost: 15, without: nil)
        #expect(copies.left(of: [item(200)]).isEmpty)
    }

    @Test func copyingTheSameAgainAddsNothing() {
        var copies = ClipboardUnreadCopies()
        for number in 1...2 { copies.leave(atMost: 20 - number, without: item(number)) }
        for _ in 0..<100 { copies.leave(atMost: 18, without: nil) }
        #expect(copies.steps.count == 2)
        #expect(copies.left(of: [item(2), item(3), item(1)]) == [item(3)])
    }

    @Test func theLowestNumberCountsForWhatWasThereAlready() {
        var copies = ClipboardUnreadCopies()
        copies.leave(atMost: 2, without: nil)
        copies.leave(atMost: 19, without: item(9))
        #expect(copies.left(of: [item(3), item(2), item(1)]) == [item(3), item(2)])
    }
}
