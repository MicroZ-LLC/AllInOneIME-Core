import Foundation
import Testing
@testable import AllInOneIMECore

struct CommandTriggerProblemMessageAcceptanceTests {
    static let examples = "~ ! @"

    static let cases: [(problem: Config.CommandTriggerProblem, typed: String, en: String, zh: String)] = [
        (.notASymbol, "a", "“a” can't be used. Type a symbol, for example ~ ! @.", "“a” 不能用。请输入一个符号，例如 ~ ! @。"),
        (.notASymbol, "7", "“7” can't be used. Type a symbol, for example ~ ! @.", "“7” 不能用。请输入一个符号，例如 ~ ! @。"),
        (.typingSymbol("-"), "-", "“-” is needed for typing. Type another symbol, for example ~ ! @.",
         "“-” 打字时要用。请输入别的符号，例如 ~ ! @。"),
        (.notOffered("|"), "|", "“|” can't be used any more. Type another symbol, for example ~ ! @.",
         "“|” 不能再用了。请输入别的符号，例如 ~ ! @。"),
    ]

    @Test func theExamplesAreTheFirstThreeOfferedCharacters() {
        #expect(Config.commandTriggers.prefix(3).joined(separator: " ") == Self.examples)
    }

    @Test func eachProblemNamesTheTypedCharacterInEnglishAndChinese() {
        for entry in Self.cases {
            #expect(entry.problem.message(typed: entry.typed, language: "en") == entry.en, "\(entry.problem) en")
            #expect(entry.problem.message(typed: entry.typed, language: "zh-Hans") == entry.zh, "\(entry.problem) zh")
        }
    }

    @Test func theConfigMessageNoLongerSaysTheMagicKeyMustBeOneSymbol() {
        let these = Config.commandTriggers.joined(separator: " ")
        #expect(Config.CommandTriggerProblem.notASymbol.message(language: "en")
                == "The magic key's character must be one symbol, not a letter, digit or space. These work: \(these)")
        #expect(Config.CommandTriggerProblem.notASymbol.message(language: "zh-Hans")
                == "魔法键的字符只能是一个符号，不能是字母、数字或空格。可以用：\(these)")
        #expect(!Config.CommandTriggerProblem.notASymbol.message(language: "en").contains("The magic key must be one symbol"))
        #expect(!Config.CommandTriggerProblem.notASymbol.message(language: "zh-Hans").contains("魔法键只能是一个符号"))
    }

    @Test func theOtherConfigMessagesStay() {
        let these = Config.commandTriggers.joined(separator: " ")
        #expect(Config.CommandTriggerProblem.typingSymbol("-").message(language: "en")
                == "- is needed for typing (pinyin or Chinese punctuation), so it can't open commands. These work: \(these)")
        #expect(Config.CommandTriggerProblem.notOffered("|").message(language: "en")
                == "| can't be chosen as the magic key any more. These work: \(these)")
        #expect(Config.CommandTriggerProblem.notOffered("|").message(language: "zh-Hans") == "| 不能再选作魔法键了。可以用：\(these)")
    }

    @Test func theErrorDescriptionFollowsTheConfigMessage() {
        for language in ["en", "zh-Hans"] {
            let description = UIText.$scopedLanguage.withValue(language) { Config.CommandTriggerProblem.notASymbol.errorDescription }
            #expect(description == Config.CommandTriggerProblem.notASymbol.message(language: language), "\(language)")
        }
    }

    @Test(arguments: Cleanup079FalseTextAcceptanceTests.others)
    func theOtherLanguagesAreTheCatalogsWithTheCharacterAndTheExamplesFilledIn(_ language: String) throws {
        let keys = Set(MagicKeyRoundSevenCatalogData.rows.map(\.key))
        CatalogLookupForTests.serve(keys, in: [language])
        let english = ["“%@” can't be used. Type a symbol, for example %@.",
                       "“%@” is needed for typing. Type another symbol, for example %@.",
                       "“%@” can't be used any more. Type another symbol, for example %@."]
        let problems: [Config.CommandTriggerProblem] = [.notASymbol, .typingSymbol("-"), .notOffered("|")]
        let typed = ["a", "-", "|"]
        for (index, problem) in problems.enumerated() {
            let row = try #require(MagicKeyRoundSevenCatalogData.rows.first { $0.key == english[index] })
            let format = try #require(row.translations[language])
            let expected = try #require(InterfaceText.fill(format, [typed[index], Self.examples]))
            #expect(problem.message(typed: typed[index], language: language) == expected, "\(language) \(problem)")
        }
    }
}
