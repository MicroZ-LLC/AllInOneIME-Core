import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

private final class RimeIceBrackets: PinyinEngine {
    let base = FakeEngine()

    init() {
        base.dictionary["zorvex"] = ["Zorvex", "左"]
        base.dictionary["lim"] = ["里面", "厘米"]
    }

    func selectSchema(_ id: String) -> Bool { true }
    func processKey(_ keycode: Int32, mask: Int32) -> Bool {
        guard EnglishWordsEngine.isBracket(keycode), mask == 0, !base.input.isEmpty else { return base.processKey(keycode, mask: mask) }
        let text = base.candidates()[base.highlighted]
        if let character = keycode == 0x5B ? text.first : text.last {
            base.clearComposition()
            _ = base.takeCommit()
            committed = String(character)
        }
        return true
    }

    private var committed: String?
    func takeCommit() -> String? {
        defer { committed = nil }
        return committed ?? base.takeCommit()
    }

    func snapshot() -> EngineSnapshot { base.snapshot() }
    func selectCandidate(onPage index: Int) -> Bool { base.selectCandidate(onPage: index) }
    func commitComposition() -> String? { base.commitComposition() }
    var rawInput: String { base.rawInput }
    func clearComposition() { base.clearComposition() }
    func setAsciiMode(_ on: Bool) { base.setAsciiMode(on) }
}

@Suite("Bracket keys on librime's English candidates")
struct BracketKeysEnglishCandidateTests {
    static let candidate = "Zorvex"
    static let longer = "Zorvexal"

    static func key(_ character: Character) -> Int32 { Int32(character.asciiValue ?? 0) }

    static func engine(_ scheme: PinyinScheme, words: [String] = []) -> (TextReplacementsEngine, EnglishWordsEngine) {
        let level = EnglishWordsEngine(base: RimeIceBrackets(), dictionary: EnglishDictionary([]), words: words)
        _ = level.selectSchema(scheme.schema)
        return (TextReplacementsEngine(base: level) { [:] }, level)
    }

    struct Typed: Equatable {
        var document: String
        var composing = false
    }

    static func type(_ letters: String, down: Int = 0, then bracket: Character, into engine: PinyinEngine) -> Typed {
        engine.clearComposition()
        _ = engine.takeCommit()
        for key in letters.unicodeScalars { _ = engine.processKey(Int32(key.value), mask: 0) }
        for _ in 0..<down { _ = engine.processKey(RimeKey.down, mask: 0) }
        let handled = engine.processKey(Self.key(bracket), mask: 0)
        return Typed(document: (engine.takeCommit() ?? "") + (handled ? "" : String(bracket)), composing: engine.snapshot().isComposing)
    }

    @Test(arguments: [PinyinScheme.full, .xiaohe, .microsoft])
    func librimesEnglishCandidateGoesInWholeThenTheBracket(_ scheme: PinyinScheme) {
        let (engine, _) = Self.engine(scheme)
        for bracket: Character in ["[", "]"] {
            let typed = Self.type("zorvex", then: bracket, into: engine)
            #expect(typed == Typed(document: Self.candidate + String(bracket)), "\(scheme), \(bracket)")
        }
        #expect(Self.type("zorvex", down: 1, then: "[", into: engine) == Typed(document: "左"), "\(scheme): a Chinese one, rime-ice's")
        #expect(Self.type("lim", down: 1, then: "]", into: engine) == Typed(document: "米"), "\(scheme)")
    }

    @Test func onAPageWithAWordPutIn() {
        let (engine, _) = Self.engine(.full, words: [Self.longer])
        engine.clearComposition()
        for key in "zorvex".unicodeScalars { _ = engine.processKey(Int32(key.value), mask: 0) }
        #expect(engine.snapshot().candidates.map(\.text).prefix(2) == [Self.candidate, Self.longer])
        #expect(Self.type("zorvex", then: "[", into: engine) == Typed(document: Self.candidate + "["))
        #expect(Self.type("zorvex", down: 1, then: "]", into: engine) == Typed(document: Self.longer + "]"))
    }

    @Test func afterALatinLetterAsWithAnyMark() {
        let (engine, level) = Self.engine(.full)
        level.spaceBefore = true
        #expect(Self.type("zorvex", then: "[", into: engine) == Typed(document: " " + Self.candidate + "["))
        #expect(Self.type("lim", then: "[", into: engine) == Typed(document: "里"), "a Chinese character takes none")
    }

    @Test(arguments: [PinyinScheme.wubi, .quick])
    func codesKeepTheirSchemasKeys(_ scheme: PinyinScheme) {
        let (engine, _) = Self.engine(scheme)
        #expect(Self.type("zorvex", then: "[", into: engine) == Typed(document: "Z"), "\(scheme)")
    }

    @Test func theRule() {
        let (left, right) = (Self.key("["), Self.key("]"))
        #expect(EnglishWordsEngine.putsInWhole("centimeter", before: left, mask: 0, scheme: .full))
        #expect(EnglishWordsEngine.putsInWhole("😀", before: right, mask: 0, scheme: .sogou))
        #expect(!EnglishWordsEngine.putsInWhole("厘米", before: left, mask: 0, scheme: .full))
        #expect(!EnglishWordsEngine.putsInWhole("T恤", before: left, mask: 0, scheme: .full), "Chinese with Latin in it")
        #expect(!EnglishWordsEngine.putsInWhole("centimeter", before: Self.key(","), mask: 0, scheme: .full))
        #expect(!EnglishWordsEngine.putsInWhole("centimeter", before: left, mask: RimeKey.shiftMask, scheme: .full))
        for scheme in [PinyinScheme.wubi, .quick, .zhuyin] {
            #expect(!EnglishWordsEngine.putsInWhole("centimeter", before: left, mask: 0, scheme: scheme), "\(scheme)")
        }
    }
}
