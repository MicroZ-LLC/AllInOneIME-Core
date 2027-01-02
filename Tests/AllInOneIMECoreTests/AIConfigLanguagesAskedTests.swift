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

    @Test(arguments: ["我只打中文和法语", "I only type Chinese and French", "去掉英语，加上法语", "翻译成英文，打字用中文和法语"])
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

    @Test(arguments: [
        "translate into Chinese", "翻译成中文", "translate what I type into Chinese", "把我打的字翻译成中文", "translate my typing into Chinese",
        "默认翻译成中文", "default translation language Chinese", "übersetze was ich schreibe ins Chinesische",
    ])
    func theDefaultLanguageStaysWhenTheSentenceOnlyTranslates(_ sentence: String) async throws {
        #expect(try await keys(sentence, #"{"key": "defaultInput", "value": "zh"}"#).isEmpty)
    }

    @Test(arguments: ["translate what I type into French", "translate everything I'm typing into French", "边打字边翻译成法语", "translate my input to French"])
    func whatIsTranslatedIsNoInputLanguage(_ sentence: String) async throws {
        #expect(try await inputs(sentence) == nil)
    }

    @Test(arguments: [
        "translate into English, and I type Chinese and French", "Translate to English. I type Chinese and French", "翻译成英文，打字用中文和法语",
    ])
    func whatIsTypedBesideATranslationIs(_ sentence: String) async throws {
        #expect(try await inputs(sentence) == [.chinese, .french])
    }

    private func inputs(
        _ sentence: String, answered: [Language], inUse: [Language], turns: [Refinement.Turn] = []
    ) async throws -> [Language]? {
        var config = Self.config
        config.inputLanguages = inUse
        let codes = answered.map { #""\#($0.rawValue)""# }.joined(separator: ", ")
        let model = AIConfigTests.GuidedStub(answer: #"{"changes": [{"key": "inputLanguages", "value": [\#(codes)]}]}"#)
        let answer = try await AIConfigService(client: ChatClient(apple: model)).ask(sentence, turns: turns, context: .init(config: config))
        return try AIConfig.parse(answer.text).changes.first?.value.strings?.compactMap(AIConfig.inputLanguage)
    }

    @Test(arguments: [
        "remove English and add French", "add French and remove English", "add French, drop English", "去掉英语，加上法语", "加上法语，不要英语",
        "加上法语，英语不要了", "把英语去掉加上法语", "加法语把英语去掉", "replace English with French", "把英语换成法语", "フランス語を追加して英語を外す",
        "프랑스어를 추가하고 영어를 빼 줘", "ajoute le français et supprime l'anglais", "Französisch hinzufügen, Englisch entfernen", "remove EN, add FR",
        "add French, keep Chinese and drop English", "add French, no English",
    ])
    func onlyTheLanguageNamedGoes(_ sentence: String) async throws {
        #expect(try await inputs(sentence, answered: [.french], inUse: [.english, .chinese]) == [.chinese, .french])
        #expect(
            try await inputs(sentence, answered: [.french, .chinese], inUse: [.english, .chinese, .korean]) == [.chinese, .korean, .french])
    }

    @Test(arguments: [
        "add French, keep English", "add French and don't remove English", "加上法语，不要去掉英语", "add French, keep the others",
        "add French to English", "法语也加上，其他的保留",
    ])
    func whatIsKeptStays(_ sentence: String) async throws {
        #expect(try await inputs(sentence, answered: [.french], inUse: [.english, .chinese]) == [.english, .chinese, .french])
    }

    @Test(arguments: ["keep only English and add French", "只保留英语，再加法语", "add French, keep English and remove the others", "加上法语，保留英语，其他都去掉"])
    func theOthersGoWhenTheSentenceSaysSo(_ sentence: String) async throws {
        #expect(try await inputs(sentence, answered: [.french], inUse: [.english, .chinese, .korean]) == [.english, .french])
    }

    @Test(arguments: [
        "remove only English", "only remove English", "I only want to remove English", "only English should be removed",
        "only remove English, leave the others alone", "只删英文", "只去掉英语，其他不动", "仅删除英文", "僅移除英文", "只要把英语去掉",
        "remove English from all apps", "remove English, I only use the Mac at work", "remove English everywhere except in Slack",
        "在所有应用里都去掉英语", "把英语去掉，我只在公司用", "remove English but keep all the other languages",
    ])
    func onlyWhatIsToGoIsNamed(_ sentence: String) async throws {
        #expect(try await inputs(sentence, answered: [.chinese], inUse: [.english, .chinese, .korean]) == [.chinese, .korean])
    }

    @Test(arguments: [
        "remove English and only use Chinese", "only keep Chinese and remove English", "remove all but Chinese, not English", "只留中文，把英语去掉",
        "只把中文留下把英语去掉", "去掉英语，只用中文", "remove English, Chinese only", "remove English and everything except Chinese",
        "把英语去掉，所有其他语言也去掉，留中文",
    ])
    func onlyWhatIsToStayIsNamed(_ sentence: String) async throws {
        #expect(try await inputs(sentence, answered: [.chinese], inUse: [.english, .chinese, .korean]) == [.chinese])
    }

    @Test func aFollowUpTakesAwayOnlyTheLanguageItNames() async throws {
        let proposed = turns(#"{"key": "inputLanguages", "value": ["en", "zh", "ko"]}"#, "remove English and add French")
        #expect(try await inputs("add Korean", answered: [.french], inUse: [.english, .chinese], turns: proposed) == [.chinese, .korean, .french])
        let removed = turns(#"{"key": "inputLanguages", "value": ["en", "zh", "fr"]}"#, "remove English")
        #expect(try await inputs("add French", answered: [.chinese], inUse: [.english, .chinese], turns: removed) == [.chinese, .french])
    }

    @Test(arguments: [
        "I want to type in French", "我想打法语", "中文和法语", "I type Chinese and French", "输入语言换成中文和法语", "我要用法语", "French please",
    ])
    func aLanguageTheSentenceDoesNotNameStays(_ sentence: String) async throws {
        #expect(try await inputs(sentence, answered: [.french], inUse: [.english, .korean]) == [.english, .korean, .french])
    }

    @Test func shortNamesInARowAreEachNamed() async throws {
        #expect(
            try await inputs("中英法", answered: [.chinese, .english, .french], inUse: [.english, .korean])
                == [.english, .korean, .chinese, .french])
    }

    @Test(arguments: ["add French", "加上法语", "I want to type in French"])
    func aLanguageTheSentenceDoesNotNameIsNotAdded(_ sentence: String) async throws {
        #expect(
            try await inputs(sentence, answered: [.english, .chinese, .french, .hindi], inUse: [.english, .chinese])
                == [.english, .chinese, .french])
        #expect(try await inputs(sentence, answered: [.english, .chinese, .hindi], inUse: [.english, .chinese]) == nil)
    }

    @Test(arguments: ["add French", "加上法语", "I want to type in French"])
    func theDefaultLanguageStaysWhenTheSentenceNamesAnother(_ sentence: String) async throws {
        #expect(try await keys(sentence, #"{"key": "defaultInput", "value": "zh"}"#).isEmpty)
    }

    @Test(arguments: ["add French", "加上法语"])
    func addingALanguagePutsNoUnnamedOneFirst(_ sentence: String) async throws {
        #expect(
            try await inputs(sentence, answered: [.chinese, .english, .french], inUse: [.english, .chinese])
                == [.english, .chinese, .french])
    }

    @Test(arguments: [
        "add French", "加上法语", "also French please", "フランス語を追加して", "enable French", "I want to type in French", "启用法语",
        "フランス語も使いたい", "프랑스어도 추가해 줘", "aktiviere Französisch",
    ])
    func addingALanguageDoesNotMakeItTheDefault(_ sentence: String) async throws {
        let answered: [Language] = [.french, .english, .chinese]
        #expect(try await inputs(sentence, answered: answered, inUse: [.english, .chinese]) == [.english, .chinese, .french])
        #expect(
            try await inputs(sentence, answered: [.chinese, .english, .french], inUse: [.english, .chinese])
                == [.english, .chinese, .french])
    }

    @Test(arguments: ["add French", "加上法语", "keep French", "保留法语", "enable French", "启用法语"])
    func aLanguageInUseIsNotMovedByAddingOrKeepingIt(_ sentence: String) async throws {
        let inUse: [Language] = [.english, .chinese, .french]
        #expect(try await inputs(sentence, answered: [.french, .english, .chinese], inUse: inUse) == nil)
        #expect(try await inputs(sentence, answered: [.chinese, .english, .french], inUse: inUse) == nil)
    }

    @Test(arguments: ["add French and make it the default", "add French and put it first", "加上法语，放在最前面", "加上法语，设为默认",
                      "add French before English", "type in French by default", "以法语为主", "先法语后英语", "把法语加到最上面", "フランス語を一番上に追加して", "프랑스어를 맨 위에 추가해 줘",
                      "Französisch ganz oben hinzufügen", "ajoute le français en tête", "añade francés al principio"])
    func aLanguageAddedGoesFirstWhenTheSentenceAsks(_ sentence: String) async throws {
        #expect(
            try await inputs(sentence, answered: [.french, .english, .chinese], inUse: [.english, .chinese])
                == [.french, .english, .chinese])
    }

    @Test(arguments: ["remove Korean", "去掉韩语", "remove Korean, keep Chinese and English", "只留中文和英文"])
    func takingALanguageAwayLeavesTheOrder(_ sentence: String) async throws {
        #expect(
            try await inputs(sentence, answered: [.chinese, .english], inUse: [.english, .chinese, .korean]) == [.english, .chinese])
    }

    @Test(arguments: ["replace Korean with French", "把韩语换成法语"])
    func aReplacementTakesNoOtherLanguagesPlace(_ sentence: String) async throws {
        let inUse: [Language] = [.english, .chinese, .korean]
        #expect(try await inputs(sentence, answered: [.french, .english, .chinese], inUse: inUse) == [.english, .chinese, .french])
    }

    @Test(arguments: ["add French and only show three candidates", "加上法语，候选只显示三个", "add French, and type only slowly",
                      "加上法语，每页只显示五个", "add French and just 5 per page"])
    func onlyAboutAnotherSettingTakesNoLanguageAway(_ sentence: String) async throws {
        #expect(try await inputs(sentence, answered: [.french], inUse: [.english, .chinese]) == [.english, .chinese, .french])
    }

    @Test(arguments: ["keep Chinese", "add Chinese", "保留中文", "replace Korean with Chinese", "enable Chinese", "启用中文"])
    func keepingOrAddingALanguageDoesNotMakeItTheDefault(_ sentence: String) async throws {
        #expect(try await keys(sentence, #"{"key": "defaultInput", "value": "zh"}"#).isEmpty)
    }

    @Test(arguments: ["keep Chinese and make it the default", "把英语换成中文", "换成中文", "输入法改为中文", "switch from English to Chinese"])
    func theDefaultLanguageChangesWhenAnotherTakesItsPlace(_ sentence: String) async throws {
        #expect(try await keys(sentence, #"{"key": "defaultInput", "value": "zh"}"#) == ["defaultInput"])
    }

    @Test(arguments: ["关闭英语，启用法语", "turn English off, turn on French", "deactivate English and activate French"])
    func enablingOneLanguageKeepsNoOther(_ sentence: String) async throws {
        #expect(try await inputs(sentence, answered: [.chinese, .french], inUse: [.english, .chinese]) == [.chinese, .french])
        #expect(try await inputs(sentence, answered: [.french, .chinese], inUse: [.english, .chinese]) == [.chinese, .french])
    }

    @Test(arguments: ["make Chinese the active language", "turn on autocomplete and use Chinese", "开启自动补全，输入语言用中文"])
    func enablingSomethingElseLeavesTheLanguageToTheSentence(_ sentence: String) async throws {
        let autocomplete = sentence.hasPrefix("make") ? "" : #"{"key": "autocomplete", "value": true}, "#
        let (result, line) = try await outcome(sentence, autocomplete + #"{"key": "defaultInput", "value": "zh"}"#)
        guard case let .success(preview) = result else {
            Issue.record("\(result) \(line ?? "")")
            return
        }
        #expect(preview.rows.map(\.key).contains("defaultInput"), "\(preview.rows.map(\.key))")
    }

    @Test(arguments: ["add French and keep English as the default", "加上法语，英语还是默认", "English stays first, add French", "add French, but keep English first",
                      "加上法语，默认不变", "add French, don't change the default", "add French, not first", "加上法语，英语放在最前面", "add French, English in first place"])
    func theOrderAskedForOneLanguageIsNotAnothers(_ sentence: String) async throws {
        #expect(try await inputs(sentence, answered: [.french, .english, .chinese], inUse: [.english, .chinese]) == [.english, .chinese, .french])
        #expect(try await keys(sentence, #"{"key": "defaultInput", "value": "fr"}"#).isEmpty)
    }

    @Test(arguments: ["keep French and put English first", "保留法语，把英语放在最前面", "keep French, English is the default"])
    func theOrderAskedForOneLanguageIsNotAKeptOnes(_ sentence: String) async throws {
        let inUse: [Language] = [.english, .chinese, .french]
        #expect(try await inputs(sentence, answered: [.french, .english, .chinese], inUse: inUse) == nil)
        #expect(try await keys(sentence, #"{"key": "defaultInput", "value": "fr"}"#).isEmpty)
    }

    @Test(arguments: [
        "keep Chinese and English in that order", "garde le chinois et l'anglais dans cet ordre", "keep Chinese and French, drop English as the default",
        "stop using English as the default, keep Chinese", "保留中文，取消英语默认", "keep Chinese and move English down from the top",
    ])
    func aKeptLanguageMovesUpWhenAnotherOneGivesItsPlaceUp(_ sentence: String) async throws {
        #expect(try await keys(sentence, #"{"key": "defaultInput", "value": "zh"}"#) == ["defaultInput"])
    }

    @Test(arguments: ["keep French first", "keep French and make it the default", "keep French, but put it first", "保留法语，放在最前面"])
    func aKeptLanguageGoesFirstWhenTheSentenceAsks(_ sentence: String) async throws {
        let inUse: [Language] = [.english, .chinese, .french]
        #expect(try await inputs(sentence, answered: [.french, .english, .chinese], inUse: inUse) == [.french, .english, .chinese])
    }

    @Test(arguments: [
        "just enable French", "only enable French", "just turn French on", "I just want to enable French", "只启用法语就行", "nur Französisch aktivieren",
        "seulement activer le français", "solo activar francés", "só ativar francês",
    ])
    func justEnablingALanguageTakesNoneAway(_ sentence: String) async throws {
        #expect(try await inputs(sentence, answered: [.french], inUse: [.english, .chinese]) == [.english, .chinese, .french])
    }

    @Test(arguments: ["only enable English and Chinese", "只启用英语和中文", "nur Englisch und Chinesisch aktivieren", "只启用中文和英文，其他都关掉"])
    func onlyEnablingWhatIsInUseTakesTheRestAway(_ sentence: String) async throws {
        #expect(try await inputs(sentence, answered: [.english, .chinese], inUse: [.english, .chinese, .korean]) == [.english, .chinese])
    }

    @Test(arguments: [
        "加上法语，放在英语前面", "add French and put it before English", "add French and make it the default instead of English", "add French and put English last",
        "add French, English is no longer the default", "add French and remove English as the default",
        "Französisch hinzufügen und ganz oben vor Englisch stellen", "ajoute le français et mets-le en tête avant l'anglais",
    ])
    func anAddedLanguageGoesBeforeTheOneNamed(_ sentence: String) async throws {
        #expect(try await inputs(sentence, answered: [.french, .english, .chinese], inUse: [.english, .chinese])?.first == .french)
    }

    @Test(arguments: ["默认是英语，改成中文", "The default is English, change it to Chinese", "别默认英语，用中文", "put Chinese and Korean first"])
    func theDefaultNamedBesideItsReplacementChanges(_ sentence: String) async throws {
        #expect(try await keys(sentence, #"{"key": "defaultInput", "value": "zh"}"#) == ["defaultInput"])
    }

    @Test func onlyTheseNamesTheLanguagesBefore() async throws {
        let inUse: [Language] = [.english, .chinese, .korean]
        #expect(try await inputs("中文和英文，打字只用这两种", answered: [.english, .chinese], inUse: inUse) == [.english, .chinese])
    }

    @Test(arguments: ["put English last", "把英语放到最后", "Chinese first"])
    func theOrderChangesWhenTheSentenceAsks(_ sentence: String) async throws {
        #expect(try await inputs(sentence, answered: [.chinese, .english], inUse: [.english, .chinese]) == [.chinese, .english])
    }

    @Test(arguments: ["默认用中文", "start in Chinese", "default to pinyin", "把默认语言从英语换成中文"])
    func theDefaultLanguageChangesToTheOneNamed(_ sentence: String) async throws {
        #expect(try await keys(sentence, #"{"key": "defaultInput", "value": "zh"}"#) == ["defaultInput"])
    }

    @Test(arguments: ["use pinyin", "改成拼音", "replace English with pinyin", "I want pinyin", "change my input to pinyin", "默认用拼音"])
    func aScriptAskedForBecomesTheDefault(_ sentence: String) async throws {
        #expect(try await keys(sentence, #"{"key": "defaultInput", "value": "zh"}"#) == ["defaultInput"])
    }

    @Test(arguments: ["输入中文，变成法语", "convert my input to French", "加上法语，输入语言不变", "add French to both input and results"])
    func aWordAboutInputDoesNotKeepTheTranslationLanguages(_ sentence: String) async throws {
        #expect(try await keys(sentence, #"{"key": "outputLanguages", "value": ["en", "ja", "zh", "fr"]}"#) == ["outputLanguages"])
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
