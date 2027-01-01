import Foundation
import Testing
@testable import AllInOneIMECore

struct AIConfigLanguagesAskedTests {
    typealias Outcome = Result<AIConfig.Preview, AIConfig.Failure>

    static let config: Config = {
        var config = Config.default
        config.outputLanguages = ["en", "ja", "zh"].compactMap(AIConfig.outputLanguage)
        config.inputLanguages = [.english, .chinese]
        config.candidateLayout = .vertical
        return config
    }()

    func outcome(_ sentence: String, _ changes: String, note: String = "已修改语言", turns: [Refinement.Turn] = []) async throws -> (
        Outcome, String?
    ) {
        let model = AIConfigTests.GuidedStub(answer: #"{"changes": [\#(changes)], "note": "\#(note)"}"#)
        let answer = try await AIConfigService(client: ChatClient(apple: model)).ask(
            sentence, turns: turns, context: .init(config: Self.config))
        let proposal = try AIConfig.parse(answer.text)
        let env = AIConfig.Environment(chinese: true, typedText: sentence)
        let outcome = AIConfig.preview(proposal, config: Self.config, environment: env)
        guard case let .failure(failure) = outcome else { return (outcome, nil) }
        return (outcome, AIConfig.failureLine(failure, proposal: proposal, config: Self.config, environment: env))
    }

    func keys(_ sentence: String, _ changes: String) async throws -> [String] {
        guard case let .success(preview) = try await outcome(sentence, changes).0 else { return [] }
        return preview.rows.map(\.key)
    }

    static let outputs = #"{"key": "outputLanguages", "value": ["en", "zh", "fr"]}"#
    static let inputs = #"{"key": "inputLanguages", "value": ["zh", "fr"]}"#

    @Test(arguments: ["选错回头改", "選錯回頭改", "魔法", "hello there", "Fix it later", "今天天气不错"])
    func aSentenceThatNamesNoLanguageChangesNone(_ sentence: String) async throws {
        let (both, line) = try await outcome(sentence, Self.outputs + "," + Self.inputs)
        #expect(both == .failure(.notUnderstood) && line == "没能把这句话变成设置", "\(both) \(line ?? "")")
        #expect(try await outcome(sentence, #"{"key": "defaultInput", "value": "zh"}"#).0 == .failure(.notUnderstood))
    }

    @Test func aGuessAboutLanguagesTakesTheOtherGuessesWithIt() async throws {
        #expect(try await outcome("选错回头改", Self.inputs + #",{"key": "typeOutMistakes", "value": true}"#).0 == .failure(.notUnderstood))
    }

    @Test func theRestOfARequestStaysWithoutTheLanguagesItDoesNotName() async throws {
        #expect(try await keys("候选横排", #"{"key": "candidateLayout", "value": "horizontal"},"# + Self.inputs) == ["candidateLayout"])
    }

    @Test(arguments: [
        "翻译成英文、中文和法语", "translate into English, Chinese and French", "中英法", "输出语言加法语", "EN, ZH, FR", "traduire en français",
        "フランス語も", "三种语言", "输出改成简中", "輸出改成繁中", "加上韩文", "加上日語", "añade ingles y frances", "en, zh, fr",
    ])
    func aSentenceThatNamesLanguagesChangesThem(_ sentence: String) async throws {
        #expect(try await keys(sentence, Self.outputs) == ["outputLanguages"])
    }

    @Test(arguments: ["我只打中文和法语", "I type Chinese and French", "输入语言换成中文和法语", "中文和法语", "去掉英语，加上法语", "翻译成英文，打字用中文和法语"])
    func anInputLanguageGoesWhenTheSentenceAsks(_ sentence: String) async throws {
        #expect(try await keys(sentence, Self.inputs) == ["inputLanguages"])
    }

    @Test(arguments: [
        "get rid of English and add French", "enlève l'anglais et ajoute le français", "elimina el inglés y añade francés",
        "lösche Englisch und füge Französisch hinzu", "英語を削除してフランス語を追加", "영어를 삭제하고 프랑스어를 추가",
    ])
    func anInputLanguageGoesWhenItIsNamedBesideTheAddedOne(_ sentence: String) async throws {
        #expect(try await inputs(sentence) == [.chinese, .french])
    }

    @Test(arguments: ["再加一个法语", "add French", "Just add French", "只加一个法语", "add French too", "输入加法语", "还要法语", "フランス語も", "프랑스어도", "auch Französisch", "français aussi",
                      "add French but keep English", "保留英文，加上法语"])
    func addingAnInputLanguageKeepsTheOnesInUse(_ sentence: String) async throws {
        #expect(try await inputs(sentence) == [.english, .chinese, .french])
    }

    @Test(arguments: [
        "翻译成中文和法语", "translate into Chinese and French", "translate what I write into Chinese and French", "翻译成中文和法语，打开续写",
        "文書を中国語とフランス語に翻訳",
    ])
    func theInputLanguagesStayWhenTheSentenceOnlyTranslates(_ sentence: String) async throws {
        #expect(try await inputs(sentence) == nil)
    }

    @Test(arguments: ["默认中文，翻译成英文", "Default to Chinese and translate to English"])
    func theDefaultLanguageChangesBesideATranslation(_ sentence: String) async throws {
        #expect(try await keys(sentence, #"{"key": "defaultInput", "value": "zh"}"#) == ["defaultInput"])
    }

    @Test(arguments: ["今日中午见", "其中意思", "hide my ID"])
    func lettersInsideOtherWordsNameNoLanguage(_ sentence: String) async throws {
        #expect(try await keys(sentence, Self.outputs).isEmpty)
    }

    func inputs(_ sentence: String, turns: [Refinement.Turn] = []) async throws -> [Language]? {
        guard case let .success(preview) = try await outcome(sentence, Self.inputs, turns: turns).0 else { return nil }
        return preview.edits.lazy.compactMap { if case let .inputLanguages(languages) = $0 { return languages } else { return nil } }.first
    }

    @Test(arguments: ["make the keyboard faster", "the input box is too big", "输入框大一点", "output slower", "输出慢一点", "pinyin hints off", "键盘快一点"])
    func aWordAboutTypingAloneNamesNoLanguage(_ sentence: String) async throws {
        #expect(try await inputs(sentence) == nil)
        #expect(try await keys(sentence, Self.outputs).isEmpty)
    }

    @Test(arguments: ["I want pinyin", "我要用拼音打字"])
    func pinyinAddsChineseAndTakesNothingAway(_ sentence: String) async throws {
        var english = Self.config
        english.inputLanguages = [.english]
        func inputs(_ codes: String) async throws -> [AIConfig.Change] {
            let model = AIConfigTests.GuidedStub(answer: #"{"changes": [{"key": "inputLanguages", "value": [\#(codes)]}]}"#)
            let answer = try await AIConfigService(client: ChatClient(apple: model)).ask(sentence, context: .init(config: english))
            return try AIConfig.parse(answer.text).changes
        }
        #expect(try await inputs(#""en", "zh""#).count == 1)
        #expect(try await inputs(#""zh""#).isEmpty)
        #expect(try await inputs(#""en", "zh", "fr""#).isEmpty)
    }

    func turns(_ answered: String, _ instruction: String) -> [Refinement.Turn] {
        [.init(answer: ConversionResult(versions: [CandidateLine(#"{"changes": [\#(answered)]}"#)]), instruction: instruction)]
    }

    @Test(arguments: ["add French too", "再加一个法语", "add French but keep English"])
    func addingALanguageInAFollowUpKeepsTheOnesInUse(_ instruction: String) async throws {
        let row = #"{"key": "candidateLayout", "value": "horizontal"}"#
        #expect(try await inputs("候选横排", turns: turns(row, instruction)) == [.english, .chinese, .french])
    }

    @Test func aFollowUpAddsToWhatWasProposedBefore() async throws {
        let proposed = #"{"key": "inputLanguages", "value": ["zh"]}"#
        #expect(try await inputs("我只打中文", turns: turns(proposed, "再加一个法语")) == [.chinese, .french])
    }

    @Test func aFollowUpThatReplacesStillReplaces() async throws {
        let proposed = #"{"key": "inputLanguages", "value": ["en", "zh", "fr"]}"#
        #expect(try await inputs("add French", turns: turns(proposed, "不要英文了，只打中文和法语")) == [.chinese, .french])
    }

    @Test func aFollowUpAboutSomethingElseLeavesTheProposedLanguages() async throws {
        let proposed = #"{"key": "inputLanguages", "value": ["en", "zh", "ko"]}"#
        #expect(try await inputs("输入再加韩语", turns: turns(proposed, "candidates in a row too")) == [.english, .chinese, .korean])
    }
}
