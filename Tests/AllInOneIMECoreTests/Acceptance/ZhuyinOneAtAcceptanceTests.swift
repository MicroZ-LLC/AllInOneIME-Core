import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

final class BopomofoAtEngine: PinyinEngine {
    static let symbols: [Character: String] = [
        "1": "ㄅ", "q": "ㄆ", "a": "ㄇ", "z": "ㄈ", "2": "ㄉ", "w": "ㄊ", "s": "ㄋ", "x": "ㄌ", "e": "ㄍ", "d": "ㄎ",
        "c": "ㄏ", "r": "ㄐ", "f": "ㄑ", "v": "ㄒ", "5": "ㄓ", "t": "ㄔ", "g": "ㄕ", "b": "ㄖ", "y": "ㄗ", "h": "ㄘ",
        "n": "ㄙ", "u": "ㄧ", "j": "ㄨ", "m": "ㄩ", "8": "ㄚ", "i": "ㄛ", "k": "ㄜ", ",": "ㄝ", "9": "ㄞ", "o": "ㄟ",
        "l": "ㄠ", ".": "ㄡ", "0": "ㄢ", "p": "ㄣ", ";": "ㄤ", "/": "ㄥ", "-": "ㄦ",
    ]
    static let tones: [Character: String] = ["6": "ˊ", "3": "ˇ", "4": "ˋ", "7": "˙"]

    var dictionary: [String: [String]] = [
        "5j4up": ["注音", "註音", "住"],
        "5j4": ["注", "住", "註"],
        "c04m3": ["漢語", "漢", "汗"],
        "su3": ["你", "妳", "擬"],
        "su3284": ["你大", "你達"],
        "-6": ["兒", "而"],
    ]
    private(set) var selected: [String] = []
    private(set) var keys: [Int32] = []
    private var input = ""
    private var highlighted = 0
    private var commit: String?
    private var ascii = false

    func selectSchema(_ id: String) -> Bool { selected.append(id); return true }

    private func menu() -> (words: [String], length: Int) {
        guard !input.isEmpty else { return ([], 0) }
        for n in stride(from: input.count, to: 0, by: -1) {
            if let words = dictionary[String(input.prefix(n))] { return (words, n) }
        }
        return ([preedit], input.count)
    }

    private var preedit: String {
        var line = "", toned = false
        for c in input {
            if let tone = Self.tones[c] { line += tone; toned = true; continue }
            if toned { line += " "; toned = false }
            line += Self.symbols[c] ?? String(c)
        }
        return line
    }

    func processKey(_ keycode: Int32, mask: Int32) -> Bool {
        keys.append(keycode)
        if ascii { return false }
        let composing = !input.isEmpty
        if mask == 0, (0x20..<0x7F).contains(keycode), let scalar = Unicode.Scalar(UInt32(keycode)) {
            let c = Character(scalar)
            if Self.symbols[c] != nil || composing && Self.tones[c] != nil {
                input.append(c)
                highlighted = 0
                return true
            }
            if c == " ", composing, let last = input.last, Self.tones[last] != nil { return select(highlighted) }
        }
        switch keycode {
        case RimeKey.returnKey where composing:
            commit = preedit
            input = ""
            return true
        case RimeKey.backSpace where composing:
            input.removeLast()
            highlighted = 0
            return true
        case RimeKey.escape where composing:
            input = ""
            return true
        case RimeKey.down where composing:
            highlighted = min(highlighted + 1, menu().words.count - 1)
            return true
        case RimeKey.up where composing:
            highlighted = max(highlighted - 1, 0)
            return true
        default:
            return composing
        }
    }

    private func select(_ index: Int) -> Bool {
        let (words, length) = menu()
        guard words.indices.contains(index) else { return true }
        commit = (commit ?? "") + words[index]
        input.removeFirst(length)
        highlighted = 0
        return true
    }

    func takeCommit() -> String? { defer { commit = nil }; return commit }
    func snapshot() -> EngineSnapshot {
        let words = menu().words
        return EngineSnapshot(isComposing: !input.isEmpty, preedit: preedit, cursor: preedit.count,
                              candidates: words.enumerated().map { EngineCandidate(label: "\($0.offset + 1)", text: $0.element) },
                              highlighted: highlighted, isAsciiMode: ascii)
    }
    func selectCandidate(onPage index: Int) -> Bool { select(index) }
    func commitComposition() -> String? {
        guard !input.isEmpty else { return nil }
        defer { input = "" }
        let words = menu().words
        return words.indices.contains(highlighted) ? words[highlighted] : preedit
    }
    var rawInput: String { input }
    func clearComposition() { input = ""; highlighted = 0 }
    func setAsciiMode(_ on: Bool) { ascii = on }
}

@Suite("Zhuyin after the magic key (#298)", .serialized)
struct ZhuyinOneAtAcceptanceTests {
    static let shiftReturn = KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .shift)

    private func field(_ engine: BopomofoAtEngine, config adjust: (inout Config) -> Void = { _ in },
                       services more: (inout SessionServices) -> Void = { _ in }) -> FakeHost {
        var config = Config.default
        config.setOrder([Language.chinese, .english])
        config.pinyinScheme = "bopomofo"
        adjust(&config)
        let fixed = config
        var services = SessionServices(loadSettings: { fixed })
        services.levelOne = { .engine(engine) }
        services.englishDictionary = { EnglishDictionary([]) }
        more(&services)
        let host = FakeHost(services: services)
        host.focus()
        return host
    }

    @Test func zhuyinKeysAfterTheMagicKeyComposeAReadingWithItsCandidatesLineAndTheRows() throws {
        let engine = BopomofoAtEngine()
        let host = field(engine)
        host.type("@5j4up")
        #expect(engine.selected.last == "bopomofo")
        #expect(engine.rawInput == "5j4up", "the keys after @ reach Zhuyin: \(engine.rawInput)")
        #expect(host.composer.draft == "@" && host.document.isEmpty, "\(host.composer.draft) | \(host.document)")
        #expect(host.preedit.contains("ㄓㄨˋ") && host.preedit.contains("ㄧㄣ"), "the reading in Bopomofo: \(host.preedit)")
        #expect(!host.preedit.contains("5j4up"), "never the keys as typed: \(host.preedit)")

        let panel = try #require(host.panel)
        let line = try #require(panel.candidates, "Zhuyin's candidates on their own line, as pinyin's after @")
        #expect(line.contains("注音") && line.contains("註音"), "\(line)")
        #expect(panel.candidatesHighlighted == 0, "the first candidate chosen")
        #expect(host.composer.oneAt?.text == "注音", "\(String(describing: host.composer.oneAt))")
        let rows = host.composer.oneAtRows
        try #require(rows.count > 1, "one @'s rows for 注音: \(rows.map(\.id))")
        #expect(panel.rows.count == host.composer.oneAtVisible.count, "the rows are one @'s: \(panel.rows.map(\.text))")
        #expect(!panel.rows.contains { $0.text == "註音" }, "the candidates are not rows: \(panel.rows.map(\.text))")
        #expect(panel.highlighted == 0, "the first row chosen")

        #expect(panel.shown.rows.map(\.text) == ["注音", "註音", "住"], "on screen, the candidates: \(panel.shown.rows.map(\.text))")
        host.press(FakeHost.down)
        #expect(host.composer.oneAtHighlighted == 0 && engine.rawInput == "5j4up", "↓ is a key of the candidates: \(engine.rawInput)")

        host.send(.pick(0))
        #expect(host.composer.draft == "@注音" && engine.rawInput.isEmpty, "\(host.composer.draft)")
        host.press(FakeHost.down)
        #expect(host.panel?.shown.highlighted == 1 && host.composer.oneAtHighlighted == 1)
        host.press(FakeHost.up)
        #expect(host.panel?.highlighted == 0)
        #expect(host.document.isEmpty)
    }

    @Test func aZhuyinKeyThatIsAMarkStartsTheReadingRightAfterTheMagicKey() {
        let engine = BopomofoAtEngine()
        let host = field(engine)
        host.type("@-6")
        #expect(engine.rawInput == "-6", "\(engine.rawInput)")
        #expect(host.composer.draft == "@" && host.document.isEmpty, "\(host.composer.draft) | \(host.document)")
        #expect(host.composer.oneAt?.text == "兒")
        #expect(host.panel?.candidates?.contains("兒") == true, "\(String(describing: host.panel?.candidates))")
    }

    @Test func aCandidatePickedGoesIntoTheTextAndTheNextKeysComposeAgain() throws {
        let engine = BopomofoAtEngine()
        let host = field(engine)
        host.type("@c04m3")
        #expect(host.composer.oneAt?.text == "漢語", "\(String(describing: host.composer.oneAt))")
        host.press(FakeHost.space)
        #expect(host.composer.draft == "@漢語" && engine.rawInput.isEmpty, "\(host.composer.draft) | \(engine.rawInput)")
        #expect(host.document.isEmpty, "a pick stays in one @'s text: \(host.document)")
        #expect(host.composer.oneAt?.text == "漢語" && !host.composer.oneAtRows.isEmpty)

        host.type("5j4")
        #expect(engine.rawInput == "5j4" && host.composer.draft == "@漢語", "\(engine.rawInput) | \(host.composer.draft)")
        #expect(host.composer.oneAt?.text == "漢語注", "\(String(describing: host.composer.oneAt))")
        #expect(host.panel?.candidates?.contains("住") == true, "\(String(describing: host.panel?.candidates))")
        host.press(FakeHost.right)
        #expect(host.panel?.candidatesHighlighted == 1, "→ moves along the candidates line")
        #expect(host.composer.oneAt?.text == "漢語住", "the rows follow the candidate chosen")
        host.press(FakeHost.space)
        #expect(host.composer.draft == "@漢語住" && engine.rawInput.isEmpty, "\(host.composer.draft)")
        #expect(host.document.isEmpty)

        host.press(Self.shiftReturn)
        #expect(host.document == "@漢語住", "\(host.document)")
    }

    @Test func digitsWhileAReadingIsOpenAreZhuyinKeysNotACandidateOrARowNumber() {
        let engine = BopomofoAtEngine()
        let host = field(engine)
        host.type("@su")
        for (key, typed) in [("3", "su3"), ("2", "su32"), ("8", "su328"), ("4", "su3284")] {
            host.type(key)
            #expect(engine.rawInput == typed, "\(key): \(engine.rawInput)")
            #expect(host.composer.draft == "@" && host.document.isEmpty, "\(key): \(host.composer.draft) | \(host.document)")
            #expect(host.composer.draftCommand == nil && host.composer.oneAt != nil, "\(key): still one @")
            #expect(host.composer.oneAtHighlighted == 0 && host.panel?.highlighted == 0, "\(key): no row picked by number")
            #expect(host.panel?.candidatesHighlighted == 0, "\(key): no candidate picked by number")
        }
        #expect(host.composer.oneAt?.text == "你大", "\(String(describing: host.composer.oneAt))")
    }

    @Test(MemorySecrets()) func traditionalCharactersStayTraditionalFromTheCandidatesToWhatARowSends() async throws {
        var config = TCA.config(.taiwan)
        config.pinyinScheme = "bopomofo"
        let fixed = config
        let server = fixed.anthropic.baseURL.flatMap { URL(string: $0)?.host } ?? ""
        RAStubProtocol.enqueue(server, .answer("OK"))
        try await withInterfaceLanguage("en") {
            let engine = BopomofoAtEngine()
            let host = field(engine, config: { $0 = fixed }) { services in
                services.programInstalled = { _ in true }
                services.converter = Converter(client: BedrockClient(session: RAStubProtocol.session()), loadConfig: { fixed },
                                               loadKey: { _, _ in "sk-test" }, loadJargon: { _ in [] })
            }
            #expect(host.composer.chineseCharacters == .taiwan)
            host.type("@c04m3")
            let line = try #require(host.panel?.candidates)
            #expect(line.contains("漢語") && !line.contains("汉语"), "\(line)")
            #expect(host.composer.oneAt?.text == "漢語")
            host.press(FakeHost.space)
            #expect(host.composer.draft == "@漢語", "\(host.composer.draft)")
            let shown = (host.panel?.rows ?? []).map(\.text).joined(separator: " ")
            #expect(TCA.simplified(in: shown).isEmpty, "\(shown)")

            let rows = host.composer.oneAtRows
            let improve = try #require(rows.firstIndex { if case let .write(command) = $0 { command.name == "improve" } else { false } },
                                       "@improve's row for a Chinese text: \(rows.map(\.id))")
            for _ in 0..<improve { host.press(FakeHost.down) }
            #expect(host.composer.oneAtHighlighted == improve)
            host.press(FakeHost.enter)
            #expect(host.settle { !RAStubProtocol.bodies(server).isEmpty }, "nothing was sent")
            let sent = try #require(try RAStubProtocol.bodies(server).map(TCA.Sent.init).first)
            #expect(sent.last.contains("漢語") && TCA.simplified(in: sent.last).isEmpty, "\(sent.last)")
            #expect(sent.system.contains("Traditional Chinese (Taiwan)"), "\(sent.system)")
            #expect(!sent.system.contains("Simplified Chinese"), "\(sent.system)")
        }
    }
}
