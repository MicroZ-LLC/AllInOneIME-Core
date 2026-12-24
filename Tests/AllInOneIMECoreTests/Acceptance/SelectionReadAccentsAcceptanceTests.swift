import AllInOneIMETestSupport
import Testing
@testable import AllInOneIMECore

struct USLayout: KeyTranslator {
    static let letters: [UInt16: (plain: String, option: String)] = [
        0x04: ("a", "å"), 0x06: ("c", "ç"), 0x08: ("e", "´"), 0x11: ("n", "˜"), 0x16: ("s", "ß"), 0x18: ("u", "¨"), 0x35: ("`", "`"),
    ]
    static let dead: [UInt16: UInt32] = [0x08: 1, 0x18: 2, 0x35: 3]
    static let composed: [UInt32: [String: String]] = [1: ["e": "é", "a": "á"], 2: ["u": "ü"], 3: ["a": "à", "e": "è"]]
    static let alone: [UInt32: String] = [1: "´", 2: "¨", 3: "`"]

    func translate(usage: UInt16, _ modifiers: KeyModifiers, state: inout UInt32, deadKeys: Bool) -> String {
        guard let key = Self.letters[usage] else { return "" }
        let option = modifiers.contains(.option)
        if option, deadKeys, let accent = Self.dead[usage] {
            state = accent
            return ""
        }
        let text = option ? key.option : key.plain, accent = state
        state = 0
        guard deadKeys, accent != 0 else { return text }
        return Self.composed[accent]?[text] ?? (Self.alone[accent] ?? "") + text
    }
}

@Suite(.serialized)
struct SelectionReadAccentsAcceptanceTests {
    typealias Rig = SelectionReadRig

    static let codes: [String: UInt16] = ["a": 0x00, "c": 0x08, "e": 0x0E, "s": 0x01, "u": 0x20, "`": 0x32]

    static func option(_ letter: String) -> KeyEvent {
        let code = codes[letter] ?? 0, symbol = ["a": "å", "c": "ç", "s": "ß"][letter] ?? ""
        return KeyEvent(keyCode: code, characters: symbol, charactersIgnoringModifiers: letter, modifiers: .option)
    }

    static func plain(_ letter: String) -> KeyEvent { KeyEvent(keyCode: codes[letter] ?? 0, characters: letter) }

    static let accents: [(keys: [KeyEvent], text: String)] = [
        ([option("e"), plain("e")], "é"), ([option("u"), plain("u")], "ü"), ([option("`"), plain("a")], "à"),
        ([option("a")], "å"), ([option("c")], "ç"), ([option("s")], "ß"),
    ]

    static func reading(_ magicKey: Rig.MagicKey, chinese: Bool = false, told: Rig.Told = .notEmpty) -> Rig {
        Rig(magicKey, told: told, chinese: chinese) { $0.keyTranslator = { USLayout() } }
    }

    @Test(arguments: Rig.MagicKey.allCases, accents.indices)
    func accentsTypedWhileReadingStandInTheRequest(magicKey: Rig.MagicKey, index: Int) async {
        let (keys, text) = Self.accents[index]
        await withInterfaceLanguage("en") {
            for before in ["", "please caf", "question caf"] where !(before.isEmpty && text == "à") {
                let rig = Self.reading(magicKey)
                rig.type(before)
                for key in keys {
                    rig.press(key)
                    rig.expectStillReading("\"\(before)\" \(text)")
                }
                rig.type(" is it")
                rig.expectStillReading("\"\(before)\" \(text), typed on")
                #expect(rig.composer.draft == rig.composer.commandTrigger + before + text + " is it", "\(rig.shown)")
                rig.press(FakeHost.enter)
                rig.host.answerFieldReads()
                rig.host.settle(timeout: 10) { !rig.requests.isEmpty }
                rig.expectAskedOnce(aboutSelection: true, holding: [text + " is it"], "\"\(before)\" \(text)")
            }
        }
    }

    @Test(arguments: Rig.MagicKey.allCases)
    func aSentenceThatStartsWithAGraveAccentKeepsTheRead(magicKey: Rig.MagicKey) async {
        await withInterfaceLanguage("en") {
            let rig = Self.reading(magicKey)
            for key in [Self.option("`"), Self.plain("a")] { rig.press(key) }
            rig.type(" la carte")
            #expect(rig.composer.draft == rig.composer.commandTrigger + "à la carte", "\(rig.shown)")
            #expect(rig.composer.selectionPending, "the read was ended: \(rig.shown)")
        }
    }

    @Test(arguments: accents.indices)
    func inTheChineseModeToo(index: Int) async {
        let (keys, text) = Self.accents[index]
        await withInterfaceLanguage("en") {
            let rig = Self.reading(.at, chinese: true)
            rig.type("fanyi ")
            for key in keys { rig.press(key) }
            rig.expectStillReading(text)
            guard keys.count == 2 else { return }
            rig.press(FakeHost.enter)
            rig.host.answerFieldReads()
            rig.expectAskedOnce(aboutSelection: true, holding: ["翻译" + text], text)
        }
    }

    @Test func twoAccentsInARowKeepTheRead() async {
        await withInterfaceLanguage("en") {
            let rig = Self.reading(.at)
            rig.type("r")
            for key in [Self.option("e"), Self.plain("e"), Self.option("s"), Self.option("e"), Self.plain("e")] { rig.press(key) }
            rig.expectStillReading("typed")
            #expect(rig.composer.draft == "@réßé", "\(rig.shown)")
        }
    }

    @Test func anAccentTakesAWaitingReturnBack() async {
        await withInterfaceLanguage("en") {
            for keys in [[Self.option("e"), Self.plain("e")], [Self.option("c")]] {
                let rig = Self.reading(.at)
                rig.type("make it")
                rig.press(FakeHost.enter)
                keys.forEach { rig.press($0) }
                rig.expectStillReading("typed on")
                rig.host.answerFieldReads()
                rig.quiet()
                rig.expectNothingDone("the Return was taken back")
            }
        }
    }

    static let edits = [KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}", modifiers: .option),
                        KeyEvent(keyCode: VirtualKey.right, characters: "\u{F703}", modifiers: .option),
                        KeyEvent(keyCode: VirtualKey.delete, characters: "\u{7F}", modifiers: .option)]

    @Test(arguments: edits.indices, ["make it shorter", "question make it"])
    func optionWithAnArrowOrBackspaceIsNoText(index: Int, typed: String) async {
        await withInterfaceLanguage("en") {
            let rig = Self.reading(.at)
            rig.type(typed)
            rig.press(Self.edits[index])
            #expect(!rig.composer.selectionPending, "\(rig.shown)")
            rig.press(FakeHost.escape)
            rig.press(FakeHost.escape)
            #expect(rig.host.document == rig.document && rig.host.selection == rig.selection, "\(rig.shown)")
        }
    }
}
