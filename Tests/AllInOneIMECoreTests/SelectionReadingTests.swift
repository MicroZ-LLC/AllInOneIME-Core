import Foundation
import Testing
@testable import AllInOneIMECore

struct SelectionReadingTests {
    static func opened(with told: String? = nil, follows: Bool = true, rangeTold: Bool? = true, isFirstCharacter: Bool = false) -> SelectionReading {
        var reading = SelectionReading()
        reading.open(with: told.map { Composer.Selection(text: $0) }, follows: { follows }, rangeTold: { rangeTold },
                     isFirstCharacter: { isFirstCharacter })
        return reading
    }

    static let enter = SelectionReading.Parked(what: .actionKeyTap, row: nil, isRowChosen: false, runs: false)

    @Test func aSelectionToldWithTheKeyIsReadAtOnce() {
        let reading = Self.opened(with: "hello")
        #expect(reading.selection?.text == "hello" && reading.fits && !reading.isReading && !reading.isInTheWay)
        let long = Self.opened(with: String(repeating: "a", count: Composer.maxSelectionLength + 1))
        #expect(long.selection != nil && !long.fits)
    }

    @Test func oneThatFollowsIsAwaitedThenReadOrNot() {
        var reading = Self.opened()
        #expect(reading.isReading && reading.mayCome && reading.isInTheWay && reading.selection == nil)
        reading.end(found: true)
        reading.take(Composer.Selection(text: "hello"))
        #expect(reading.selection?.text == "hello" && !reading.isReading)
        var failed = Self.opened()
        failed.end(found: false)
        #expect(failed.step == .unread && failed.isInTheWay && failed.isUnread)
        var nothing = Self.opened(rangeTold: false)
        nothing.end(found: false)
        #expect(nothing.step == .none && !nothing.isInTheWay && !nothing.isUnread)
    }

    @Test func aReadGivenUpSupposesASelection() {
        var reading = Self.opened(rangeTold: nil)
        reading.giveUp()
        #expect(reading.step == .unread && reading.rangeTold == true && reading.isInTheWay)
        reading.selectionIsGone()
        #expect(reading.step == .none && !reading.isInTheWay && !reading.isUnread)
        var done = Self.opened(with: "hello")
        done.giveUp()
        #expect(done.selection?.text == "hello", "nothing to give up")
    }

    @Test func blanksAreNoSelection() {
        let blank = Self.opened(with: " \n", follows: false)
        #expect(blank.step == .none && blank.selection == nil && !blank.isInTheWay && !blank.isUnread)
        #expect(!Self.opened(isFirstCharacter: true).isInTheWay, "a page's empty box tells its first character")
    }

    @Test func onlyASelectionThatIsToldButNotReadStaysUnread() {
        #expect(Self.opened(follows: false).step == .unread)
        #expect(Self.opened(follows: false, rangeTold: nil).step == .none)
        #expect(Self.opened(follows: false, rangeTold: false).step == .none)
    }

    @Test func aParkedKeyIsTakenOnceAndGoesWithTheRead() {
        var reading = Self.opened()
        reading.park(Self.enter)
        #expect(reading.takeParked()?.what == .actionKeyTap && reading.parked == nil)
        reading.park(Self.enter)
        reading.reset()
        #expect(reading.parked == nil && reading.step == .none)
        reading.park(Self.enter)
        reading.open(with: nil, follows: { true }, rangeTold: { true }, isFirstCharacter: { false })
        #expect(reading.parked == nil)
    }
}
