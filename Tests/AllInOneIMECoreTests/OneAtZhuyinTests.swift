import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(MacTerms())
struct OneAtZhuyinTests {
    final class ZhuyinKeysEngine: PinyinEngine {
        let base = FakeEngine()

        init() {
            base.dictionary["5j4"] = ["注", "住", "註"]
            base.dictionary["5j4up"] = ["注音", "註音", "住"]
            base.dictionary["su3"] = ["你", "妳", "擬"]
            base.dictionary["-6"] = ["兒", "而"]
        }

        func selectSchema(_ id: String) -> Bool { id == PinyinScheme.zhuyin.schema }

        func processKey(_ keycode: Int32, mask: Int32) -> Bool {
            if !base.ascii, mask == 0, let scalar = Unicode.Scalar(UInt32(keycode)) {
                let c = Character(scalar)
                if "125890,./;-".contains(c) || !base.input.isEmpty && "3467".contains(c) {
                    base.keys.append((keycode, mask))
                    base.input.append(c)
                    base.highlighted = 0
                    return true
                }
            }
            return base.processKey(keycode, mask: mask)
        }

        func takeCommit() -> String? { base.takeCommit() }
        func snapshot() -> EngineSnapshot { base.snapshot() }
        func selectCandidate(onPage index: Int) -> Bool { base.selectCandidate(onPage: index) }
        func commitComposition() -> String? { base.commitComposition() }
        var rawInput: String { base.rawInput }
        func clearComposition() { base.clearComposition() }
        func setAsciiMode(_ on: Bool) { base.setAsciiMode(on) }
    }

    func composer() -> (Composer, ZhuyinKeysEngine) {
        let engine = ZhuyinKeysEngine()
        let c = Composer(engine: engine, actionKey: .enter)
        c.commands = Command.builtins
        c.pinyinScheme = .zhuyin
        return (c, engine)
    }

    func type(_ s: String, _ c: Composer) {
        for ch in s { _ = c.handleKeyDown(ch == "@" ? FakeHost.at : ch == " " ? spaceKey : k(String(ch))) }
    }

    @Test func zhuyinComposesAfterTheMagicKey() throws {
        let (c, engine) = composer()
        type("@5j4up", c)
        #expect(engine.rawInput == "5j4up" && c.draft == "@", "\(engine.rawInput) \(c.draft)")
        #expect(c.engineState.candidates.map(\.text) == ["注音", "註音", "住"])
        #expect(c.oneAt?.text == "注音" && !c.oneAtRows.isEmpty, "\(String(describing: c.oneAt))")
        _ = c.handleKeyDown(spaceKey)
        #expect(c.draft == "@注音" && !c.engineState.isComposing, "\(c.draft)")
        type("5j4", c)
        #expect(engine.rawInput == "5j4" && c.draft == "@注音" && c.oneAt?.text == "注音注", "\(engine.rawInput) \(c.draft)")
    }

    @Test func digitsInAReadingAreZhuyinKeys() throws {
        let (c, engine) = composer()
        type("@su3", c)
        #expect(engine.rawInput == "su3" && c.draft == "@" && c.oneAt?.text == "你", "\(engine.rawInput) \(c.draft)")
        type("2", c)
        #expect(engine.rawInput == "su32" && c.draft == "@" && c.draftCommand == nil && c.oneAtHighlighted == 0, "\(c.draft)")
    }

    @Test func aMarkThatStartsASyllableStartsTheText() throws {
        let (c, engine) = composer()
        type("@-6", c)
        #expect(engine.rawInput == "-6" && c.draft == "@" && c.oneAt?.text == "兒", "\(engine.rawInput) \(c.draft)")
        let full = Composer(engine: FakeEngine(), actionKey: .enter)
        full.commands = Command.builtins
        _ = full.handleKeyDown(FakeHost.at)
        #expect(commits(full.handleKeyDown(k("-"))).first == "@" && full.draft.isEmpty)
    }

    @Test func lettersStillFindCommands() throws {
        let (c, engine) = composer()
        type("@im", c)
        #expect(engine.rawInput == "im" && c.oneAt?.letters == "im")
        #expect(c.paletteMatches.contains { $0.name == "improve" })
    }

    @Test func thePanelShowsTheCandidatesLine() {
        var config = Config.default
        config.setOrder([Language.chinese, .english])
        config.pinyinScheme = PinyinScheme.zhuyin.rawValue
        let fixed = config
        var services = SessionServices(loadSettings: { fixed })
        services.levelOne = { .engine(ZhuyinKeysEngine()) }
        let host = FakeHost(services: services)
        host.focus()
        host.type("@5j4up")
        #expect(host.composer.typesZhuyin)
        #expect(host.panel?.candidates?.contains("注音") == true, "\(String(describing: host.panel?.candidates))")
        #expect(host.document.isEmpty)
    }
}
