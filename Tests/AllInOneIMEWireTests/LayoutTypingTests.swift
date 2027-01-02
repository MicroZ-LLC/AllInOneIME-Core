@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import AllInOneIMETestSupport
import Foundation
import Testing

@Suite(.serialized)
struct LayoutTypingTests {
    private final class Host: WireHost, @unchecked Sendable {
        var hasLayout = true

        func perform(_ output: SessionOutput, in session: ComposerSession) {}
        func panel(shown: Bool, in session: ComposerSession) {}
        func later(_ seconds: TimeInterval, _ work: @escaping @Sendable () -> Void) {}

        func frenchLayout(in session: ComposerSession) -> TypingLayout? {
            guard hasLayout else { return nil }
            return TypingLayout(
                stroke: { key in
                    switch (key.scan, key.modifiers.contains(.rightOption)) {
                    case (0x10, false): .text("a", unmodified: "a")
                    case (0x12, false): .text("e", unmodified: "e")
                    case (0x0B, true): .text("@", unmodified: "à")
                    case (0x39, false): .text(" ", unmodified: " ")
                    case (0x1A, false): .dead("^")
                    default: nil
                    }
                }, compose: { dead, text in text == "e" ? "ê" : text == " " ? dead : nil })
        }
    }

    private static let q = WireKey(vk: 0x51, scan: 0x10, text: "q")
    private static let e = WireKey(vk: 0x45, scan: 0x12, text: "e")
    static let hat = WireKey(vk: 0xDB, scan: 0x1A, text: "[")
    private static let space = WireKey(vk: 0x20, scan: 0x39, text: " ")
    static let backspace = WireKey(vk: 0x08, scan: 0x0E, text: "\u{8}")
    private static let left = WireKey(vk: 0x25, scan: 0x4B, extended: true)

    private func session(_ language: Language = .french, secure: Bool = false, host: Host = Host()) -> ComposerSession {
        let composer = Composer(engine: LatinEngine())
        composer.setInputMode(language)
        var field = GoldenWriter.notepad
        field.secure = secure
        return ComposerSession(sid: 1, field: field, peer: .trustedClient, composer: composer, host: host, allowsForeground: false) { $0() }
    }

    private func press(_ session: ComposerSession, _ key: WireKey) -> (handled: Bool, text: String) {
        let (handled, outputs) = session.keyDown(KeyFrame(sid: 1, t: 1000, key: key))
        return (handled, outputs.reduce(into: "") { if case let .commit(text, _, _, _) = $1 { $0 += text } })
    }

    @Test func aKeyTypesWhatItsLayoutHas() {
        let session = session()
        #expect(press(session, Self.q) == (true, "a"))
        #expect(press(session, Self.space) == (false, ""))
        #expect(press(session, Self.left) == (false, ""))
    }

    @Test func anAccentWaitsForItsLetter() {
        let session = session()
        #expect(press(session, Self.hat) == (true, "") && press(session, Self.e) == (true, "ê"))
        #expect(press(session, Self.hat) == (true, "") && press(session, Self.q) == (true, "^a"))
        #expect(press(session, Self.hat) == (true, "") && press(session, Self.space) == (true, "^"))
        #expect(press(session, Self.hat) == (true, "") && press(session, Self.backspace) == (true, ""))
        #expect(press(session, Self.e) == (true, "e"))
        #expect(press(session, Self.hat) == (true, "") && press(session, Self.left) == (false, "^"))
        #expect(press(session, Self.e) == (true, "e"))
    }

    @Test(arguments: ["private", "secure", "layout", "scopes", "focus"])
    func anAccentWaitsOnlyInTheFieldItWasTypedIn(_ change: String) {
        let session = session()
        _ = session.focus(serial: 1, field: nil)
        let before = session.field
        #expect(press(session, Self.hat) == (true, ""))
        var changed = before
        switch change {
        case "private": changed.scopes = [WireField.privateScope]
        case "secure": changed.secure = true
        case "layout": changed.layout += "x"
        case "scopes": changed.scopes = [1]
        default: break
        }
        _ = session.focus(serial: change == "focus" ? 2 : 1, field: changed)
        if change == "secure" { _ = session.focus(serial: 1, field: before) }
        #expect(press(session, Self.e) == (true, change == "scopes" ? "ê" : "e"))
    }

    @Test(arguments: [[hat], [hat, backspace]])
    func anAccentTypedWithShiftEndsTheHold(_ keys: [WireKey]) {
        let session = session()
        let shift = WireKey(vk: 0x10, scan: 0x2A, text: "", textIgnoringModifiers: "", modifiers: [.shift, .leftShift])
        if keys.count > 1 { _ = press(session, keys[0]) }
        _ = press(session, shift)
        #expect(session.input.shiftHold.held != nil)
        _ = press(session, keys[keys.count - 1])
        #expect(session.input.shiftHold.held == nil)
    }

    @Test func theMagicKeyOfTheLayoutOpensTheCommands() {
        let session = session()
        let key = WireKey(vk: 0x30, scan: 0x0B, text: "0", modifiers: [.option, .rightOption])
        #expect(press(session, key) == (true, ""))
        #expect(session.composer.draft == "@")
        #expect(press(session, Self.q) == (true, "") && session.composer.draft == "@a")
    }

    @Test(arguments: [Modifiers.control, .command, [.option, .leftOption]])
    func aShortcutIsLeftAlone(held: Modifiers) {
        var key = Self.q
        key.modifiers = held
        #expect(press(session(), key) == (false, ""))
    }

    @Test func onlyFrenchIsTypedOnIt() {
        #expect(press(session(.english), Self.q) == (false, ""))
        #expect(press(session(secure: true), Self.q) == (false, ""))
        let none = Host()
        none.hasLayout = false
        #expect(press(session(host: none), Self.q) == (false, ""))
    }
}
