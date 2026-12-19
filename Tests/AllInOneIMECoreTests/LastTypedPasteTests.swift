import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// The paste guard of `LastTyped` (`pastedAt`, `pasteJustSeen(now:)`), 0.7.9 "teams-at-ax", pass B (items 2, 3 and 5 of
// DESIGN.md; review-27-final.md bullets 2 and 3, review-29.md, REPORT-r3.md reviewer points 1 and 2). Unit tests, outside
// Acceptance: the session-level reproductions are TeamsAtPasteGuardAcceptanceTests.
//
//   - Item 3 (a test gap; these pass today, see the mutation proof in the commit's report): ⌘V, ⌘⇧V and ⌃V passed on to the
//     app set `pastedAt` (`pasteJustSeen` is true right after); ⌘⌫, ⌘X and ⌃U, which empty the box, do not.
//   - Item 5 (the window): the paste counts for 0.5 s (true at +0.5 s, false after).
//   - Item 2: the guard is kept through `extend` (a character typed, or text put in, after the paste: today they clear it)
//     and is cleared only by a real forgetting: a click, another field, a ⌫ past the record, another passed-on key that
//     typed nothing (which sets it anew only for a paste), and by its 0.5 s expiry.
@Suite(.serialized)
struct LastTypedPasteTests {
    static let commandV = KeyEvent(keyCode: 0x09, characters: "v", charactersIgnoringModifiers: "v", modifiers: .command)
    static let commandShiftV = KeyEvent(keyCode: 0x09, characters: "V", charactersIgnoringModifiers: "V", modifiers: [.command, .shift])
    static let controlV = KeyEvent(keyCode: 0x09, characters: "\u{16}", charactersIgnoringModifiers: "v", modifiers: .control)
    static let commandBackspace = KeyEvent(keyCode: VirtualKey.delete, characters: "\u{7F}", modifiers: .command)
    static let commandX = KeyEvent(keyCode: 0x07, characters: "x", charactersIgnoringModifiers: "x", modifiers: .command)
    static let controlU = KeyEvent(keyCode: 0x20, characters: "\u{15}", charactersIgnoringModifiers: "u", modifiers: .control)
    static let backspace = KeyEvent(keyCode: VirtualKey.delete, characters: "\u{7F}")

    static let pastes: [(name: String, key: KeyEvent)] = [("⌘V", commandV), ("⌘⇧V", commandShiftV), ("⌃V", controlV)]
    static let emptying: [(name: String, key: KeyEvent)] = [("⌘⌫", commandBackspace), ("⌘X", commandX), ("⌃U", controlU)]

    /// The time of the paste (an exact binary fraction: the window's edge is compared exactly).
    static let at: TimeInterval = 100

    /// A memory that saw `key` go on to the app at `at`, typing nothing.
    static func passed(_ key: KeyEvent, at time: TimeInterval = at) -> LastTyped {
        var typed = LastTyped()
        typed.answered(key, passedOn: true, inserted: nil, at: time)
        return typed
    }

    // MARK: - Item 3: which keys are a paste

    @Test(arguments: pastes.map(\.name))
    func aPasteKeyPassedOnSetsThePasteGuard(name: String) throws {
        let key = try #require(Self.pastes.first { $0.name == name }?.key)
        let typed = Self.passed(key)
        #expect(typed.pastedAt == Self.at, "\(name): pastedAt \(String(describing: typed.pastedAt))")
        #expect(typed.pasteJustSeen(now: Self.at + 0.1), "\(name): not seen right after the paste")
    }

    @Test(arguments: emptying.map(\.name))
    func aShortcutThatEmptiesTheBoxIsNoPaste(name: String) throws {
        let key = try #require(Self.emptying.first { $0.name == name }?.key)
        let typed = Self.passed(key)
        #expect(typed.pastedAt == nil && !typed.pasteJustSeen(now: Self.at + 0.1), "\(name): taken for a paste: \(typed)")
    }

    /// A paste the session itself took (not passed on to the app) is no paste the app made.
    @Test func aPasteTheSessionTookIsNoPasteGuard() {
        var typed = LastTyped()
        typed.answered(Self.commandV, passedOn: false, inserted: nil, at: Self.at)
        #expect(typed.pastedAt == nil && !typed.pasteJustSeen(now: Self.at))
    }

    /// A paste after a paste is a new one (the second's time), and a shortcut that empties the box after a paste ends it.
    @Test func theLastPassedOnKeyDecides() {
        var typed = Self.passed(Self.commandV)
        typed.answered(Self.commandX, passedOn: true, inserted: nil, at: Self.at + 0.2)
        #expect(typed.pastedAt == nil, "⌘V then ⌘X: \(typed)")
        typed.answered(Self.controlV, passedOn: true, inserted: nil, at: Self.at + 0.3)
        #expect(typed.pastedAt == Self.at + 0.3, "⌘X then ⌃V: \(typed)")
    }

    // MARK: - Item 5: the window

    @Test func theWindowIsHalfASecond() {
        let typed = Self.passed(Self.commandV)
        #expect(typed.pasteJustSeen(now: Self.at), "at the paste")
        #expect(typed.pasteJustSeen(now: Self.at + 0.5), "at +0.5 s the paste still counts")
        #expect(!typed.pasteJustSeen(now: Self.at + 0.6), "at +0.6 s it is over")
        #expect(!LastTyped().pasteJustSeen(now: 0), "no paste, no guard")
    }

    // MARK: - Item 2: kept through the next character

    /// A character typed after the paste does not end the guard: the paste, "a", ⌫ is the review's sequence.
    @Test func aCharacterTypedAfterThePasteKeepsTheGuard() {
        for (name, key) in Self.pastes {
            var typed = Self.passed(key)
            typed.answered(k("a"), passedOn: true, inserted: nil, at: Self.at + 0.1, told: .text("b"), staleHost: true)
            #expect(typed.pastedAt == Self.at && typed.pasteJustSeen(now: Self.at + 0.2), "\(name), a: \(typed)")
            typed.answered(Self.backspace, passedOn: true, inserted: nil, at: Self.at + 0.2, staleHost: true)
            #expect(typed.pastedAt == Self.at && typed.pasteJustSeen(now: Self.at + 0.3), "\(name), a, ⌫: \(typed)")
            #expect(!typed.pasteJustSeen(now: Self.at + 0.6), "\(name): the window still ends after 0.5 s: \(typed)")
        }
    }

    /// Text put in (a pick, a row) after the paste is kept through as well: it is not what the app pasted.
    @Test func textPutInAfterThePasteKeepsTheGuard() {
        var typed = Self.passed(Self.commandV)
        typed.putIn("你好", at: Self.at + 0.1)
        #expect(typed.pastedAt == Self.at && typed.pasteJustSeen(now: Self.at + 0.2), "\(typed)")
    }

    // MARK: - Item 2: a real forgetting ends it

    @Test func aClickEndsTheGuard() {
        for stale in [false, true] {
            var typed = Self.passed(Self.commandV)
            typed.pointed(staleHost: stale)
            #expect(typed.pastedAt == nil && !typed.pasteJustSeen(now: Self.at + 0.1), "stale \(stale): \(typed)")
        }
    }

    @Test func anotherFieldEndsTheGuard() {
        var typed = Self.passed(Self.commandV)
        typed.blurred(app: "com.example.editor", keeping: false)
        #expect(typed.pastedAt == nil && !typed.pasteJustSeen(now: Self.at + 0.1), "\(typed)")
        var forgotten = Self.passed(Self.commandV)
        forgotten.forget()
        #expect(forgotten.pastedAt == nil, "\(forgotten)")
    }

    @Test func aBackspacePastTheRecordEndsTheGuard() {
        var typed = Self.passed(Self.commandV)
        typed.answered(Self.backspace, passedOn: true, inserted: nil, at: Self.at + 0.1)
        #expect(typed.pastedAt == nil && !typed.pasteJustSeen(now: Self.at + 0.2), "\(typed)")
    }

    /// Another passed-on key that typed nothing: an arrow, a shortcut that empties the box.
    @Test func anotherKeyThatTypedNothingEndsTheGuard() {
        for (name, key) in Self.emptying + [("↓", FakeHost.down)] {
            var typed = Self.passed(Self.commandV)
            typed.answered(key, passedOn: true, inserted: nil, at: Self.at + 0.1)
            #expect(typed.pastedAt == nil && !typed.pasteJustSeen(now: Self.at + 0.2), "⌘V then \(name): \(typed)")
        }
    }
}
