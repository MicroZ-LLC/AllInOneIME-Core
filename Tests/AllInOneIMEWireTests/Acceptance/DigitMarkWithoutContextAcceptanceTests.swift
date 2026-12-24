import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

struct DigitMarkWithoutContextAcceptanceTests {
    final class HeldMarkEngine: PinyinEngine {
        static let marks: [Character: String] = [".": "。", ",": "，", ":": "："]

        private var held: Character?
        private var pending: String?
        private var remembersDigit = false

        private var rows: [String] { held.map { [String($0), Self.marks[$0] ?? ""] } ?? [] }

        func forgetTypedDigit() { remembersDigit = false }

        func processKey(_ keycode: Int32, mask: Int32) -> Bool {
            guard mask & RimeKey.releaseMask == 0 else { return false }
            let typed = Character(Unicode.Scalar(UInt32(keycode)) ?? " "), digit = (0x30...0x39).contains(keycode)
            if let mark = held {
                put(String(mark))
                if digit { remembersDigit = true }
                return !digit
            }
            guard let mark = Self.marks[typed] else {
                if mask == 0 { remembersDigit = digit }
                return false
            }
            if remembersDigit { held = typed } else { put(mark) }
            return true
        }

        private func put(_ text: String) {
            pending = (pending ?? "") + text
            (held, remembersDigit) = (nil, false)
        }

        func takeCommit() -> String? {
            defer { pending = nil }
            return pending
        }

        func snapshot() -> EngineSnapshot {
            EngineSnapshot(isComposing: held != nil, preedit: rawInput, cursor: rawInput.count,
                           candidates: rows.enumerated().map { EngineCandidate(label: String($0.offset + 1), text: $0.element) })
        }

        func selectCandidate(onPage index: Int) -> Bool {
            guard rows.indices.contains(index) else { return false }
            put(rows[index])
            return true
        }

        func commitComposition() -> String? {
            guard let first = rows.first else { return nil }
            put(first)
            return takeCommit()
        }

        var rawInput: String { held.map { String($0) } ?? "" }
        func clearComposition() { held = nil }
        func setAsciiMode(_ on: Bool) {}
    }

    final class Client {
        let tellsTheText: Bool
        private let session: ComposerSession
        private(set) var document: String
        private var time: UInt64 = 1000

        init(tellsTheText: Bool, there: String = "") {
            let composer = Composer(engine: HeldMarkEngine())
            composer.setInputMode(.chinese)
            (self.tellsTheText, document) = (tellsTheText, there)
            session = ComposerSession(sid: 1, field: GoldenWriter.notepad, peer: WirePeer.trustedClient, composer: composer,
                                      host: TestHost(), allowsForeground: true, enqueue: { _ in })
        }

        func type(_ text: String) throws {
            for character in text {
                let colon: (vk: UInt16, scan: UInt16, shift: Bool)? = character == ":" ? (0xBA, 0x27, true) : nil
                let key = try #require(colon ?? GoldenWriter.usKey(character))
                time += 100
                let wire = WireKey(vk: key.vk, scan: key.scan, text: String(character), textIgnoringModifiers: String(character),
                                   modifiers: key.shift ? [.shift, .leftShift] : [])
                let caret = document.utf16.count
                let context = tellsTheText ? WireContext(sel: [caret, caret], before: document) : nil
                let (handled, outputs) = session.keyDown(KeyFrame(sid: 1, t: time, key: wire, ctx: context))
                for case let .commit(text, _, _, _) in outputs { document += text }
                if !handled { document += String(character) }
            }
        }

        func clickBehind(_ text: String) { document = text }
    }

    static let numbers = ["3.14", "10:30", "1,000", "12:30:45", "1,234.5"]
    static let marks: [(typed: String, chinese: String)] = [(".", "。"), (",", "，"), (":", "：")]

    @Test(arguments: numbers)
    func withoutAContextANumberStaysOne(_ number: String) throws {
        let client = Client(tellsTheText: false)
        try client.type(number)
        #expect(client.document == number)
    }

    @Test(arguments: numbers)
    func withAContextANumberStaysOne(_ number: String) throws {
        let client = Client(tellsTheText: true)
        try client.type(number)
        #expect(client.document == number)
    }

    @Test(arguments: [true, false])
    func behindChineseTextTheMarkIsChinese(_ tellsTheText: Bool) throws {
        for mark in Self.marks {
            let client = Client(tellsTheText: tellsTheText, there: "你好")
            try client.type(mark.typed)
            #expect(client.document == "你好" + mark.chinese)
        }
    }

    @Test func whereTheContextTellsAnotherCharacterTheTypedDigitDoesNotCount() throws {
        for mark in Self.marks {
            let client = Client(tellsTheText: true)
            try client.type("3")
            client.clickBehind("你好")
            try client.type(mark.typed)
            #expect(client.document == "你好" + mark.chinese)
        }
    }
}
