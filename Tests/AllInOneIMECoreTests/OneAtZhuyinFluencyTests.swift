import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(MacTerms())
struct OneAtZhuyinFluencyTests {
    final class FluencyBopomofoEngine: PinyinEngine {
        static let keys = Array("1qaz2wsxedcrfv5tgbyhnujm8ik,9ol.0p;/- 6347")
        static let symbols = Array("ㄅㄆㄇㄈㄉㄊㄋㄌㄍㄎㄏㄐㄑㄒㄓㄔㄕㄖㄗㄘㄙㄧㄨㄩㄚㄛㄜㄝㄞㄟㄠㄡㄢㄣㄤㄥㄦˉˊˇˋ˙")
        static let tones = Set(" 6347")
        static let picks = Array("!@#$%^&*()")

        var dictionary: [String: [String]] = [
            "su3cl3": ["你好", "妳好"],
            "su3cl": ["你好", "妳好"],
            "su3cl ": ["你蒿"],
            "g4r,4": ["世界", "視界"],
            "-6": ["兒", "而"],
            "-t": ["兒吃"],
        ]
        private(set) var spaces = 0
        private var picked: [(keys: String, text: String)] = []
        private var open = ""
        private var highlighted = 0
        private var commit: String?
        private var ascii = false

        func selectSchema(_ id: String) -> Bool { true }

        private func menu() -> (words: [String], length: Int) {
            guard !open.isEmpty else { return ([], 0) }
            for n in stride(from: open.count, to: 0, by: -1) {
                if let words = dictionary[String(open.prefix(n))] { return (words, n) }
            }
            return ([], 0)
        }

        private var composing: Bool { !picked.isEmpty || !open.isEmpty }

        private var text: String {
            let (words, length) = menu()
            let rest = words.indices.contains(highlighted) ? words[highlighted] + Self.bopomofo(open.dropFirst(length))
                : Self.bopomofo(Substring(open))
            return picked.map(\.text).joined() + rest
        }

        static func bopomofo(_ keys: Substring) -> String {
            String(keys.map { key in Self.keys.firstIndex(of: key).map { Self.symbols[$0] } ?? key })
        }

        func processKey(_ keycode: Int32, mask: Int32) -> Bool {
            if ascii { return false }
            if keycode == RimeKey.space, composing { spaces += 1 }
            if mask == 0, (0x20..<0x7F).contains(keycode), let scalar = Unicode.Scalar(UInt32(keycode)) {
                let c = Character(scalar)
                let toneGoesOn = !open.isEmpty && open.last.map { !Self.tones.contains($0) } == true
                if PinyinScheme.zhuyinInitials.contains(c) || Self.tones.contains(c) && toneGoesOn {
                    open.append(c)
                    highlighted = 0
                    return true
                }
                if c == " ", !open.isEmpty { return pick(highlighted) }
                if c == " ", let last = picked.popLast() {
                    open = last.keys
                    highlighted = menu().words.firstIndex(of: last.text) ?? 0
                    return true
                }
            }
            if mask == RimeKey.shiftMask, !open.isEmpty, let scalar = Unicode.Scalar(UInt32(keycode)),
               let place = Self.picks.firstIndex(of: Character(scalar)) { return pick(place) }
            guard composing else { return false }
            switch keycode {
            case RimeKey.returnKey:
                commit = text
                clearComposition()
            case RimeKey.escape:
                clearComposition()
            case RimeKey.down:
                highlighted = min(highlighted + 1, max(menu().words.count - 1, 0))
            case RimeKey.up:
                highlighted = max(highlighted - 1, 0)
            default:
                break
            }
            return true
        }

        private func pick(_ index: Int) -> Bool {
            let (words, length) = menu()
            guard words.indices.contains(index) else { return true }
            picked.append((String(open.prefix(length)), words[index]))
            open.removeFirst(length)
            highlighted = 0
            return true
        }

        func takeCommit() -> String? { defer { commit = nil }; return commit }
        func snapshot() -> EngineSnapshot {
            let line = picked.map(\.text).joined() + Self.bopomofo(Substring(open))
            return EngineSnapshot(isComposing: composing, preedit: line, cursor: line.count,
                                  candidates: menu().words.enumerated().map { EngineCandidate(label: "⇧\($0.offset + 1)", text: $0.element) },
                                  highlighted: highlighted, isAsciiMode: ascii)
        }
        func selectCandidate(onPage index: Int) -> Bool { pick(index) }
        func commitComposition() -> String? {
            guard composing else { return nil }
            defer { clearComposition() }
            return text
        }
        var rawInput: String { picked.map(\.keys).joined() + open }
        func clearComposition() { (picked, open, highlighted) = ([], "", 0) }
        func setAsciiMode(_ on: Bool) { ascii = on }
    }

    func composer() -> (Composer, FluencyBopomofoEngine) {
        let engine = FluencyBopomofoEngine()
        let c = Composer(engine: engine, actionKey: .enter)
        c.commands = Command.builtins
        c.pinyinScheme = .zhuyin
        c.horizontalCandidates = true
        return (c, engine)
    }

    static func shiftDigit(_ place: Int) -> KeyEvent {
        let digit = String(place % 10), shifted = String(FluencyBopomofoEngine.picks[(place + 9) % 10])
        return KeyEvent(keyCode: 0, characters: shifted, charactersIgnoringModifiers: digit, modifiers: .shift)
    }

    func type(_ s: String, _ c: Composer) {
        for ch in s { _ = c.handleKeyDown(ch == "@" ? FakeHost.at : ch == " " ? spaceKey : k(String(ch))) }
    }

    func field(_ engine: FluencyBopomofoEngine) -> FakeHost {
        var config = Config.default
        config.setOrder([Language.chinese, .english])
        config.pinyinScheme = PinyinScheme.zhuyin.rawValue
        let fixed = config
        var services = SessionServices(loadSettings: { fixed })
        services.levelOne = { .engine(engine) }
        services.englishDictionary = { EnglishDictionary([]) }
        let host = FakeHost(services: services)
        host.focus()
        return host
    }

    @Test func aRowTakesTheTextShownWithoutPressingSpace() {
        let (c, engine) = composer()
        type("@su3cl", c)
        #expect(c.oneAt?.text == "你好", "\(String(describing: c.oneAt))")
        _ = c.handleKeyDown(enterKey)
        #expect(c.draft == "@你好" && !engine.snapshot().isComposing, "\(c.draft)")
        #expect(engine.spaces == 0, "\(engine.spaces) Spaces")

        let (moved, other) = composer()
        type("@su3cl3", moved)
        _ = moved.handleKeyDown(FakeHost.right)
        #expect(moved.oneAt?.text == "妳好", "\(String(describing: moved.oneAt))")
        _ = moved.handleKeyDown(enterKey)
        #expect(moved.draft == "@妳好", "\(moved.draft)")
        #expect(other.spaces == 0, "\(other.spaces) Spaces")
    }

    @Test func aPickStillComposedIsTheTextTheRowsAreFor() {
        let (c, engine) = composer()
        type("@su3cl3", c)
        _ = c.handleKeyDown(FakeHost.right)
        _ = c.handleKeyDown(spaceKey)
        #expect(engine.rawInput == "su3cl3" && c.engineState.isComposing && c.engineState.candidates.isEmpty)
        #expect(c.draft == "@" && c.oneAt?.text == "妳好", "\(c.draft) \(String(describing: c.oneAt))")
        type("g4r,4", c)
        #expect(engine.rawInput == "su3cl3g4r,4" && c.oneAt?.text == "妳好世界", "\(String(describing: c.oneAt))")
        _ = c.handleKeyDown(enterKey)
        #expect(c.draft == "@妳好世界", "\(c.draft)")
    }

    @Test func noCandidatesLineOnceAllIsPicked() throws {
        let engine = FluencyBopomofoEngine()
        let host = field(engine)
        host.type("@su3cl3")
        #expect(host.panel?.candidates?.contains("你好") == true)
        host.press(FakeHost.space)
        #expect(engine.rawInput == "su3cl3" && host.composer.oneAt?.text == "你好" && host.document.isEmpty)
        #expect(host.panel?.candidates == nil, "\(String(describing: host.panel?.candidates))")
        #expect(host.panel?.candidatesHint == nil)
        #expect(try #require(host.panel).rows.isEmpty == false)
    }

    @Test func theFooterSaysReturnAsksOnceAFollowUpIsAllPicked() throws {
        let (c, engine) = composer()
        c.setInputMode(.english)
        type("@question", c)
        _ = c.handleKeyDown(KeyEvent(keyCode: VirtualKey.tab, characters: "\t"))
        type("rust", c)
        _ = c.handleKeyDown(enterKey)
        _ = c.receive(ConversionResult(versions: [CandidateLine("A language.")]), isFinal: true, id: 1)
        try #require(c.isQuestionChat && c.canRefine)
        c.setInputMode(.chinese)
        type("su3cl3", c)
        let en = PanelPresenter(config: .default, language: "en")
        #expect(en.model(for: c).footer.hasPrefix("Space picks · ⏎ puts it in · "), "\(en.model(for: c).footer)")
        _ = c.handleKeyDown(spaceKey)
        #expect(engine.rawInput == "su3cl3" && c.refineIsComposing && !c.wordsToPick)
        #expect(en.model(for: c).footer.hasPrefix("⏎ ask · "), "\(en.model(for: c).footer)")
        _ = c.handleKeyDown(enterKey)
        #expect(c.refinements.last?.instruction == "你好")
    }

    @Test func zhuyinKeysThatArentLettersNameNoCommand() {
        let (c, engine) = composer()
        type("@-t", c)
        #expect(engine.rawInput == "-t" && c.oneAt?.letters == nil, "\(String(describing: c.oneAt))")
        #expect(!c.oneAtRows.contains(.command(.translate)), "\(c.oneAtRows.map(\.id))")

        let (spaced, other) = composer()
        type("@j s", spaced)
        #expect(other.rawInput == "j s" && spaced.oneAt?.letters == nil, "\(String(describing: spaced.oneAt))")
        _ = spaced.handleKeyDown(spaceKey)
        #expect(spaced.draft == "@" && other.rawInput == "j s ", "\(spaced.draft) | \(other.rawInput)")
    }

    @Test func zhuyinMarksEditTheDraftWhileTheSelectionIsRead() {
        for mark in ["-", ",", ".", "/", ";"] {
            let engine = FluencyBopomofoEngine()
            let host = field(engine)
            host.document = "hello there"
            host.selection = 0..<11
            host.selectionReadsWait = true
            var told = host.context
            told.selection = nil
            told.selectionFollows = true
            told.beforeCaret = .unknown
            host.press(FakeHost.at, with: told)
            #expect(host.composer.selectionPending, "\(mark)")
            host.type(mark)
            #expect(engine.rawInput == mark, "\(mark): \(engine.rawInput)")
            #expect(host.composer.selectionPending, "\(mark): the read still awaited")
            host.answerFieldReads()
            #expect(host.composer.selection?.text == "hello there", "\(mark): \(String(describing: host.composer.selection))")
        }
    }

    @Test func whatIsPickedNamesNoCommand() {
        let (c, engine) = composer()
        engine.dictionary["j"] = ["無", "五"]
        engine.dictionary["s"] = ["呢", "那"]
        type("@j", c)
        _ = c.handleKeyDown(Self.shiftDigit(1))
        type("s", c)
        #expect(engine.rawInput == "js" && c.oneAt?.text == "無呢", "\(engine.rawInput) \(String(describing: c.oneAt))")
        #expect(c.oneAt?.letters == nil, "\(String(describing: c.oneAt))")
        #expect(!c.oneAtRows.contains(.command(.js)), "\(c.oneAtRows.map(\.id))")
        _ = c.handleKeyDown(spaceKey)
        #expect(c.draft == "@" && engine.rawInput == "js " && c.oneAt?.text.hasPrefix("無") == true,
                "\(c.draft) | \(engine.rawInput) | \(String(describing: c.oneAt))")

        let (other, its) = composer()
        its.dictionary["i"] = ["喔"]
        its.dictionary["m"] = ["魚"]
        type("@i", other)
        _ = other.handleKeyDown(Self.shiftDigit(1))
        type("m", other)
        #expect(its.rawInput == "im" && other.oneAt?.text == "喔魚", "\(its.rawInput) \(String(describing: other.oneAt))")
        #expect(other.oneAt?.letters == nil && !other.oneAtRows.contains(.command(.improve)), "\(other.oneAtRows.map(\.id))")
    }

    @Test func aDigitAfterAPickIsZhuyins() {
        let (c, engine) = composer()
        c.commands = Command.builtins + [Command(name: "base64", kind: .run)]
        engine.dictionary["b"] = ["日"]
        type("@b", c)
        _ = c.handleKeyDown(Self.shiftDigit(1))
        type("ase6", c)
        #expect(c.draft == "@" && engine.rawInput == "base6", "\(c.draft) | \(engine.rawInput)")
        #expect(c.oneAt?.text.hasPrefix("日") == true, "\(String(describing: c.oneAt))")

        let (named, its) = composer()
        named.commands = Command.builtins + [Command(name: "base64", kind: .run)]
        type("@base6", named)
        #expect(named.draft == "@base6" && its.rawInput.isEmpty, "\(named.draft) | \(its.rawInput)")
    }

    @Test func allPickedLooksForFiles() {
        let (c, engine) = composer()
        engine.dictionary["1l4el4"] = ["報告", "抱告"]
        type("@1l4el4", c)
        #expect(c.oneAt?.text == "報告" && c.oneAtFileQuery == nil, "\(String(describing: c.oneAt))")
        _ = c.handleKeyDown(spaceKey)
        #expect(c.engineState.isComposing && c.engineState.candidates.isEmpty && c.oneAt?.text == "報告")
        #expect(c.oneAtFileQuery == "報告", "\(String(describing: c.oneAtFileQuery))")
    }

    @Test func oncePickedInTheFieldTheFooterSaysWhatReturnDoes() {
        let (c, engine) = composer()
        type("su3cl3", c)
        let en = PanelPresenter(config: .default, language: "en")
        #expect(en.model(for: c).footer == "Space picks · type @ first for commands", "\(en.model(for: c).footer)")
        _ = c.handleKeyDown(spaceKey)
        #expect(c.engineState.isComposing && c.markedText == "你好" && engine.rawInput == "su3cl3")
        #expect(en.model(for: c).footer == "⏎ puts it in", "\(en.model(for: c).footer)")
        _ = c.handleKeyDown(spaceKey)
        #expect(en.model(for: c).footer == "Space picks · type @ first for commands" || !c.engineState.isComposing)
        #expect(!c.engineState.isComposing || !c.engineState.candidates.isEmpty)
    }

    @Test func oncePickedInTheFieldThePanelStillSaysWhatReturnDoes() async {
        await withInterfaceLanguage("en") {
            let host = field(FluencyBopomofoEngine())
            host.type("su3cl3")
            host.press(FakeHost.space)
            #expect(host.preedit == "你好" && host.composer.engineState.isComposing && host.composer.engineState.candidates.isEmpty)
            #expect(host.panel?.footer == "⏎ puts it in", "\(String(describing: host.panel))")
            host.press(FakeHost.enter)
            #expect(host.document == "你好" && host.panel == nil, "\(host.document)")
        }
    }

    @Test func noSpacePicksOnceAllIsPicked() async {
        await withInterfaceLanguage("en") {
            let (c, engine) = composer()
            type("@su3cl3", c)
            let presenter = PanelPresenter(config: .default, language: "en")
            #expect(presenter.model(for: c).footer.contains("Space picks a word"), "\(presenter.model(for: c).footer)")
            _ = c.handleKeyDown(spaceKey)
            #expect(engine.rawInput == "su3cl3" && c.engineState.isComposing && c.engineState.candidates.isEmpty)
            let model = presenter.model(for: c)
            #expect(!model.footer.contains("Space"), "\(model.footer)")
            #expect(model.hints.contains { $0.key == "Esc" }, "\(model.hints)")
        }
    }
}
