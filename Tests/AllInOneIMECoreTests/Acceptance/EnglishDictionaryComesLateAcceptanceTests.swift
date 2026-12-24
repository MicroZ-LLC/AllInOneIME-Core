import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct EnglishDictionaryComesLateAcceptanceTests {
    typealias Rig = EngineRestartRig

    private static func field(typing scheme: PinyinScheme, in chosen: Language = .chinese, late: Bool) -> (rig: Rig, field: FakeHost) {
        let words = ["see", "me"]
        let rig = Rig(start: .chinese, languages: Rig.all, englishWords: late ? nil : words)
        rig.world.config.pinyinScheme = scheme.setting
        rig.world.config.englishWords = ["Hydra"]
        rig.world.ownTerms = ["dry run"]
        let field = rig.field()
        rig.choose(chosen, in: field)
        Rig.expect(chosen, in: field, "before the dictionary comes")
        rig.world.dictionary = EnglishDictionary(words)
        return (rig, field)
    }

    private static func rows(_ keys: String, in field: FakeHost) -> [String] {
        Rig.type(keys, in: field)
        defer { field.press(FakeHost.escape) }
        return field.panel?.rows.map(\.text) ?? []
    }

    @Test(arguments: PinyinScheme.allCases, [false, true])
    func learnedWordsAndOwnTermsAreOfferedInEverySchemeOfPinyin(_ scheme: PinyinScheme, dictionaryComesLate: Bool) async {
        await withInterfaceLanguage("en") {
            let field = Self.field(typing: scheme, late: dictionaryComesLate).field
            for (keys, word) in [("hydr", "Hydra"), ("dryr", "dry run")] {
                let rows = Self.rows(keys, in: field)
                #expect(rows.contains(word) == scheme.isPinyin, "\(keys): \(rows)")
            }
        }
    }

    @Test(arguments: PinyinScheme.allCases, [false, true])
    func anEnglishWordIsFirstBehindEnglishTextInFullPinyinOnly(_ scheme: PinyinScheme, dictionaryComesLate: Bool) async {
        await withInterfaceLanguage("en") {
            let field = Self.field(typing: scheme, late: dictionaryComesLate).field
            field.document = ""
            Rig.type("see  ", in: field)
            #expect(field.document == "see ", "\(field.document)")
            let rows = Self.rows("me", in: field)
            #expect(rows == (scheme == .full ? ["me", "么", "没"] : ["么", "没"]), "\(rows)")
        }
    }

    @Test(arguments: PinyinScheme.allCases)
    func everythingIsTypedAsWithTheDictionaryInTime(_ scheme: PinyinScheme) async {
        await withInterfaceLanguage("en") {
            let seen = [false, true].map { late -> [String] in
                let field = Self.field(typing: scheme, late: late).field
                field.document = ""
                return ["see ", " ", "me", " ", scheme.nihao, " ", "hydr", "2", "dryr", "2", "see ", "me ", "me", "2"].map { keys in
                    Rig.type(keys, in: field)
                    return "\(keys) → \(field.document) \(field.panel?.rows.map(\.text) ?? [])"
                }
            }
            #expect(seen[0] == seen[1])
        }
    }

    @Test(arguments: PinyinScheme.allCases, Rig.all)
    func theInputStaysWhenTheDictionaryComes(_ scheme: PinyinScheme, _ chosen: Language) async {
        await withInterfaceLanguage("en") {
            let field = Self.field(typing: scheme, in: chosen, late: true).field
            Rig.expect(chosen, in: field, "with the dictionary")
        }
    }

    @Test(arguments: PinyinScheme.allCases, ["", "@translate "])
    func pinyinLettersNotYetPickedStayWhenTheDictionaryComes(_ scheme: PinyinScheme, draft: String) async {
        await withInterfaceLanguage("en") {
            for chosenMeanwhile in [scheme, .full, .microsoft, .wubi] {
                let rig = Rig(start: .chinese, languages: Rig.all)
                rig.world.config.pinyinScheme = scheme.setting
                let field = rig.field()
                Rig.type(draft + scheme.nihao, in: field)
                let (shown, rows) = (field.preedit, field.panel?.rows.map(\.text))
                #expect(rows == ["你好", "拟好"], "\(rows ?? [])")
                rig.world.dictionary = EnglishDictionary(["see", "me"])
                rig.world.config.pinyinScheme = chosenMeanwhile.setting
                field.send(.configChanged)
                rig.tapCommand(in: field)
                #expect(field.preedit == shown && field.panel?.rows.map(\.text) == rows, "\(chosenMeanwhile) chosen meanwhile: \(field.preedit)")
                Rig.type(" ", in: field)
                let text = draft.isEmpty ? field.document : field.composer.draft
                #expect(text == draft + "你好", "\(chosenMeanwhile) chosen meanwhile: \(text)")
            }
        }
    }

    @Test(arguments: PinyinScheme.allCases)
    func theRunningEngineKeepsItsSchemeAndFullPinyinIsNotSelectedAgain(_ scheme: PinyinScheme) async {
        await withInterfaceLanguage("en") {
            let (rig, field) = Self.field(typing: scheme, late: true)
            Rig.expect(.chinese, in: field, "with the dictionary")
            #expect(Set(rig.pinyin.selected) == [scheme], "\(rig.pinyin.selected)")
            if scheme == .full { #expect(rig.pinyin.selected.count == 1, "\(rig.pinyin.selected)") }
        }
    }
}
