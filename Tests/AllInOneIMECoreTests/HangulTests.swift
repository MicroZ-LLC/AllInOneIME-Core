import Foundation
import Testing
@testable import AllInOneIMECore

struct HangulTests {
    private func type(_ jamo: String) -> (committed: String, preedit: String) {
        var hangul = HangulComposer(tables: PackData.hangul)
        var out = ""
        for j in jamo { out += hangul.feed(j) }
        return (out, hangul.preedit)
    }

    @Test func composesSyllables() {
        #expect(type("ㅎㅏㄴㄱㅡㄹ") == ("한", "글"))
        #expect(type("ㅇㅏㄴㄴㅕㅇ") == ("안", "녕"))
    }

    @Test func aFinalBeforeAVowelStartsTheNextSyllable() {
        #expect(type("ㅎㅏㄴㅏ") == ("하", "나"))
        #expect(type("ㄷㅏㄹㄱㅏ") == ("달", "가"))
    }

    @Test func compoundVowelsAndFinals() {
        #expect(type("ㄱㅗㅏ") == ("", "과"))
        #expect(type("ㅇㅡㅣ") == ("", "의"))
        #expect(type("ㄷㅏㄹㄱ") == ("", "닭"))
        #expect(type("ㅇㅓㅂㅅ") == ("", "없"))
    }

    @Test func loneJamo() {
        #expect(type("ㄱㄴ") == ("ㄱ", "ㄴ"))
        #expect(type("ㅏ") == ("", "ㅏ"))
        #expect(type("ㅏㄱ") == ("ㅏ", "ㄱ"))
        #expect(type("ㅏㄸ").preedit == "ㄸ")
        #expect(type("ㄱㅏㄸ") == ("가", "ㄸ"))
    }

    private func back(_ hangul: inout HangulComposer) -> Bool { hangul.backspace() }

    @Test func backspaceTakesBackOneKey() {
        var hangul = HangulComposer(tables: PackData.hangul)
        for j in "ㄷㅏㄹㄱ" { _ = hangul.feed(j) }
        #expect(hangul.preedit == "닭")
        #expect(back(&hangul))
        #expect(hangul.preedit == "달")
        #expect(back(&hangul))
        #expect(hangul.preedit == "다")
        #expect(back(&hangul))
        #expect(hangul.preedit == "ㄷ")
        #expect(back(&hangul))
        #expect(hangul.isEmpty)
        #expect(!back(&hangul))
    }

    @Test func flushFinishesWhatIsTyped() {
        var hangul = HangulComposer(tables: PackData.hangul)
        for j in "ㅎㅏㄴ" { _ = hangul.feed(j) }
        #expect(hangul.flush() == "한")
        #expect(hangul.isEmpty)
    }

    @Test func theUsageGivesTheKeyCodesJamo() {
        for entry in MacKeyCodes.entries {
            for shift in [false, true] {
                #expect(PackData.hangul.jamo(usage: entry.usage, shift: shift) == PackData.hangul.jamo(keyCode: entry.code, shift: shift),
                        "kVK \(entry.code)")
            }
        }
        #expect(PackData.hangul.jamo(usage: 0x14, shift: false) == "ㅂ")
        #expect(PackData.hangul.jamo(usage: 0x14, shift: true) == "ㅃ")
        #expect(PackData.hangul.jamo(usage: 0, shift: false) == nil)
        #expect(PackData.hangul.jamo(usage: 0x46, shift: false) == nil)
    }

    @Test func macAndOtherSystemsEventsTypeTheSameText() {
        let codes: [Character: UInt16] = ["d": 0x02, "k": 0x28, "s": 0x01, "u": 0x20, "g": 0x05, "t": 0x11, "p": 0x23,
                                          "y": 0x10, "r": 0x0F, "m": 0x2E, "f": 0x03, "e": 0x0E]
        func run(mac: Bool) -> ([String], String) {
            let c = Composer(engine: FakeEngine(), actionKey: .enter)
            c.hangulTables = PackData.hangul
            c.inputLanguages = [.english, .korean]
            c.setInputMode(.korean)
            var out: [String] = []
            for letter in "dkssudgktpdy gksrmf ekfr Rk" {
                guard letter != " " else {
                    out += commits(c.handleKeyDown(KeyEvent(keyCode: VirtualKey.space, characters: " ")))
                    continue
                }
                let lower = Character(letter.lowercased()), shift = letter.isUppercase
                let code = codes[lower]!
                let event = mac
                    ? KeyEvent(keyCode: code, characters: String(letter), charactersIgnoringModifiers: String(lower),
                               modifiers: shift ? .shift : [])
                    : KeyEvent(key: .character, usage: WindowsKeyCodes.usage(scanCode: Self.scanCodes[lower]!, extended: false),
                               characters: String(letter), charactersIgnoringModifiers: String(lower), modifiers: shift ? .shift : [])
                out += commits(c.handleKeyDown(event))
            }
            return (out, c.markedText)
        }
        let expected = run(mac: true)
        #expect((expected.0.joined() + expected.1).replacingOccurrences(of: " ", with: "") == "안녕하세요한글닭까")
        #expect(run(mac: false) == expected)
    }

    static let scanCodes: [Character: UInt8] = ["d": 0x20, "k": 0x25, "s": 0x1F, "u": 0x16, "g": 0x22, "t": 0x14, "p": 0x19,
                                                "y": 0x15, "r": 0x13, "m": 0x32, "f": 0x21, "e": 0x12]

    @Test func keysOfThe2SetLayout() {
        #expect(PackData.hangul.jamo(keyCode: 5, shift: false) == "ㅎ")
        #expect(PackData.hangul.jamo(keyCode: 40, shift: false) == "ㅏ")
        #expect(PackData.hangul.jamo(keyCode: 15, shift: true) == "ㄲ")
        #expect(PackData.hangul.jamo(keyCode: 35, shift: true) == "ㅖ")
        #expect(PackData.hangul.jamo(keyCode: 40, shift: true) == "ㅏ")
        #expect(PackData.hangul.jamo(keyCode: 18, shift: false) == nil)
    }
}
