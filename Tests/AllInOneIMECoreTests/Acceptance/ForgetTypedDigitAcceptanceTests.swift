import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct ForgetTypedDigitAcceptanceTests {
    enum Wrapper: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case englishWords = "EnglishWordsEngine"
        case textReplacements = "TextReplacementsEngine"

        var testDescription: String { rawValue }

        func around(_ engine: PinyinEngine) -> PinyinEngine {
            let words = EnglishWordsEngine(base: engine, dictionary: EnglishDictionary([]))
            return self == .englishWords ? words : TextReplacementsEngine(base: words) { [:] }
        }
    }

    static func press(_ character: Character, _ engine: PinyinEngine) throws {
        let key = try #require(RimeKey.map(DigitMemoryRig.key(character)))
        _ = engine.processKey(key.keycode, mask: key.mask)
    }

    @Test(arguments: Wrapper.allCases, DigitMemoryRig.marks.map(\.typed))
    func theEngineInsideIsTold(_ wrapper: Wrapper, _ mark: String) throws {
        let chinese = try #require(DigitMemoryRig.marks.first { $0.typed == mark }?.chinese)
        for told in [false, true] {
            let engine = DigitMemoryEngine(), outer = wrapper.around(engine)
            try Self.press("5", outer)
            try #require(engine.remembersDigit, "the premise: the engine saw the digit go through")
            if told { outer.forgetTypedDigit() }
            try Self.press(Character(mark), outer)
            #expect(engine.askedWhileComposing.count == (told ? 1 : 0))
            #expect(outer.takeCommit() == (told ? chinese : nil) && outer.snapshot().isComposing == !told, "5\(mark), told \(told)")
        }
    }

    @Test(arguments: Wrapper.allCases)
    func anEngineThatKeepsNoDigitNeedsNothing(_ wrapper: Wrapper) throws {
        let engine = FakeEngine(), outer = wrapper.around(engine)
        for character in "nihao" { try Self.press(character, outer) }
        outer.forgetTypedDigit()
        engine.forgetTypedDigit()
        #expect(outer.rawInput == "nihao" && engine.keys.count == 5 && outer.takeCommit() == nil)
        try Self.press(" ", outer)
        #expect(outer.takeCommit() == "你好")
    }
}
