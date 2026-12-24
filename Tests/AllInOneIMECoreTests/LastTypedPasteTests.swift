import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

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

    static let at: TimeInterval = 100

    static func passed(_ key: KeyEvent, at time: TimeInterval = at) -> LastTyped {
        var typed = LastTyped()
        typed.answered(key, passedOn: true, inserted: nil, at: time)
        return typed
    }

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

    @Test func aPasteTheSessionTookIsNoPasteGuard() {
        var typed = LastTyped()
        typed.answered(Self.commandV, passedOn: false, inserted: nil, at: Self.at)
        #expect(typed.pastedAt == nil && !typed.pasteJustSeen(now: Self.at))
    }

    @Test func theLastPassedOnKeyDecides() {
        var typed = Self.passed(Self.commandV)
        typed.answered(Self.commandX, passedOn: true, inserted: nil, at: Self.at + 0.2)
        #expect(typed.pastedAt == nil, "⌘V then ⌘X: \(typed)")
        typed.answered(Self.controlV, passedOn: true, inserted: nil, at: Self.at + 0.3)
        #expect(typed.pastedAt == Self.at + 0.3, "⌘X then ⌃V: \(typed)")
    }

    @Test func theWindowIsHalfASecond() {
        let typed = Self.passed(Self.commandV)
        #expect(typed.pasteJustSeen(now: Self.at), "at the paste")
        #expect(typed.pasteJustSeen(now: Self.at + 0.5), "at +0.5 s the paste still counts")
        #expect(!typed.pasteJustSeen(now: Self.at + 0.6), "at +0.6 s it is over")
        #expect(!LastTyped().pasteJustSeen(now: 0), "no paste, no guard")
    }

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

    @Test func textPutInAfterThePasteKeepsTheGuard() {
        var typed = Self.passed(Self.commandV)
        typed.putIn("你好", at: Self.at + 0.1)
        #expect(typed.pastedAt == Self.at && typed.pasteJustSeen(now: Self.at + 0.2), "\(typed)")
    }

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

    @Test func anotherKeyThatTypedNothingEndsTheGuard() {
        for (name, key) in Self.emptying + [("↓", FakeHost.down)] {
            var typed = Self.passed(Self.commandV)
            typed.answered(key, passedOn: true, inserted: nil, at: Self.at + 0.1)
            #expect(typed.pastedAt == nil && !typed.pasteJustSeen(now: Self.at + 0.2), "⌘V then \(name): \(typed)")
        }
    }
}
