import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct KanjiOnlyJapaneseAcceptanceTests {
    typealias Kana = OwnerDecisions075JapaneseTests

    struct System: UserLanguages { let preferred: [String] }

    struct User: Sendable, CustomTestStringConvertible {
        let interface: String?, system: [String]
        var inputs: [Language] = [.english]

        var testDescription: String { "interface \(interface ?? "as the system"), system \(system), typing \(inputs)" }

        func config(_ chinese: ChineseCharacters = .simplified, outputs: [OutputLanguage] = [.english, .japanese]) -> Config {
            var config = Kana.config(outputs: outputs, inputs: inputs)
            config.uiLanguage = interface
            config.chineseCharacters = chinese
            return config
        }

        func atTheirComputer<T>(_ body: () throws -> T) rethrows -> T {
            try Platform.$override.withValue(Platform(userLanguages: System(preferred: system)), operation: body)
        }

        static let japanese = [
            User(interface: "ja", system: ["ja-JP", "en-US"]), User(interface: "ja", system: ["en-US"]),
            User(interface: nil, system: ["ja-JP", "en-US"]), User(interface: nil, system: ["ja"]),
            User(interface: "ja", system: ["ja-JP"], inputs: [.english, .korean]),
        ]
        static let others = [
            User(interface: "en", system: ["en-US"]), User(interface: nil, system: ["en-US"]),
            User(interface: nil, system: ["en-US", "ja-JP"]), User(interface: "zh", system: ["zh-Hans-CN"]),
            User(interface: nil, system: ["zh-Hans-CN", "ja-JP"]), User(interface: "zh-Hant", system: ["zh-Hant-TW"]),
            User(interface: "ja", system: ["ja-JP"], inputs: [.chinese, .english]),
            User(interface: "ja", system: ["ja-JP"], inputs: [.english, .chinese]),
            User(interface: nil, system: ["ja-JP", "zh-Hans-CN"], inputs: [.english, .chinese]),
        ]
    }

    static let kanji = ["会議資料確認", "東京", "東京大学", "日本語", "来週月曜会議"]
    static let kana = "会議の資料を確認"
    static let characters: [ChineseCharacters] = [.simplified, .taiwan]

    @Test(arguments: User.japanese)
    func kanjiAloneIsJapaneseForAJapaneseUser(_ user: User) {
        user.atTheirComputer {
            for characters in Self.characters {
                for text in Self.kanji {
                    let found = user.config(characters).writtenLanguage(of: text)
                    #expect(found == .japanese, "\(text) (\(characters)): \(found.code)")
                }
            }
        }
    }

    @Test(arguments: User.japanese)
    func charactersJapaneseDoesNotUseAreChinese(_ user: User) {
        user.atTheirComputer {
            for text in ["你好", "我们", "这个", "发送", "你的资料"] {
                let found = user.config().writtenLanguage(of: text)
                #expect(found.isChinese, "\(text): \(found.code)")
            }
        }
    }

    @Test(arguments: User.japanese)
    func otherTextsOfAJapaneseUserAreAsBefore(_ user: User) {
        user.atTheirComputer {
            #expect(user.config().writtenLanguage(of: Self.kana) == .japanese)
            #expect(user.config().writtenLanguage(of: "please check the notes") == .english)
            #expect(user.config().writtenLanguage(of: "회의 자료 확인") == OutputLanguage("ko"))
        }
    }

    @Test(arguments: User.others)
    func kanjiAloneStaysChineseForEveryoneElse(_ user: User) {
        user.atTheirComputer {
            for characters in Self.characters {
                for text in Self.kanji {
                    let found = user.config(characters).writtenLanguage(of: text)
                    #expect(found.isChinese, "\(text) (\(characters)): \(found.code)")
                }
            }
            let simplified = user.config(.simplified), taiwan = user.config(.taiwan)
            #expect(simplified.writtenLanguage(of: "这个功能太难用了") == .chinese && simplified.writtenLanguage(of: "香港很美") == .chinese)
            #expect(simplified.writtenLanguage(of: "這個功能太難用了") == OutputLanguage("zh-Hant"))
            #expect(taiwan.writtenLanguage(of: "這個功能太難用了") == .traditionalTaiwan)
            #expect(taiwan.writtenLanguage(of: "香港很美") == .traditionalTaiwan && taiwan.writtenLanguage(of: "这个功能太难用了") == .chinese)
        }
    }

    @Test(arguments: User.japanese)
    func improveTellsTheAITheTextIsJapanese(_ user: User) {
        user.atTheirComputer {
            for text in Self.kanji {
                let (spec, system) = Kana.aiRequest(text, mode: .improve, config: user.config())
                #expect(spec.input == .japanese && spec.targets.isEmpty, "\(text): \(spec)")
                #expect(Kana.languagesNamed(system).first == "Japanese" && !system.contains("Chinese"), "\(text): \(system)")
            }
        }
    }

    @Test(arguments: User.japanese)
    func translateTreatsKanjiAsItTreatsKana(_ user: User) {
        user.atTheirComputer {
            for outputs in [[OutputLanguage.english, .japanese], [.japanese, .english], [.english, .chinese], [.japanese]] {
                let config = user.config(outputs: outputs), expected = WritingPlan.make(.translate, text: Self.kana, config: config)
                for text in Self.kanji {
                    let plan = WritingPlan.make(.translate, text: text, config: config)
                    #expect(plan == expected, "\(text) into \(outputs.map(\.code)): \(plan)")
                    #expect(SessionText.hasTranslationTarget(for: text, config: config) == (outputs != [.japanese]), "\(text)")
                }
            }
            let (spec, system) = Kana.aiRequest("会議資料確認", mode: .translate, config: user.config())
            #expect(spec.targets == [.english] && Kana.languagesNamed(system).first == "English", "\(spec.targets): \(system)")
        }
    }

    static func instructions(_ command: String, on text: String) throws -> String {
        let field = Kana.Field(english: true, selected: text, config: User.japanese[0].config())
        field.pick(command)
        return try #require(field.returnSends(), "nothing asked about \(text)").instructions
    }

    @Test func improveOnASelectionOfKanji() async throws {
        try await withInterfaceLanguage("ja") {
            let sent = try Self.instructions("improve", on: "会議資料確認")
            #expect(Kana.languagesNamed(sent).first == "Japanese" && !sent.contains("Chinese"), "\(sent)")
        }
    }

    @Test func translateOnASelectionOfKanji() async throws {
        try await withInterfaceLanguage("ja") {
            let kanji = try Self.instructions("translate", on: "会議資料確認"), kana = try Self.instructions("translate", on: Self.kana)
            #expect(kanji == kana)
        }
    }

    @Test func theListOnASelectionOfKanjiIsTheListOfKana() async throws {
        try await withInterfaceLanguage("ja") {
            let rows = ["会議資料確認", Self.kana].map { text in
                let field = Kana.Field(english: true, selected: text, config: User.japanese[0].config())
                field.host.type("@")
                return (field.kinds, (field.host.panel?.rows ?? []).map(\.text))
            }
            #expect(rows[0].0.first == "translate" && rows[0].0 == rows[1].0, "\(rows)")
            #expect(rows[0].1 == rows[1].1, "\(rows)")
        }
    }

    @Test func kanjiTypedAfterTheMagicKeyHasTheRowsOfKana() async throws {
        try await withInterfaceLanguage("ja") {
            let rows = ["会議資料確認", Self.kana].map { text in
                let field = Kana.Field(english: true, config: User.japanese[0].config())
                field.host.type("@" + text)
                return (field.kinds, (field.host.panel?.rows ?? []).map { $0.text.replacingOccurrences(of: text, with: "…") })
            }
            #expect(Array(rows[0].0.prefix(2)) == ["question", "translate"] && rows[0].0 == rows[1].0, "\(rows)")
            #expect(rows[0].1 == rows[1].1, "\(rows)")
        }
    }
}
