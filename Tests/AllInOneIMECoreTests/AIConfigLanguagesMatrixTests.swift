import Foundation
import Testing
@testable import AllInOneIMECore

struct AIConfigLanguagesMatrixTests {
    struct Case: Sendable, CustomTestStringConvertible {
        let sentence: String
        let inUse: [Language]
        let answered: [Language]
        let expected: [Language]

        init(_ sentence: String, _ inUse: String, answered: String, expected: String) {
            self.sentence = sentence
            self.inUse = Self.languages(inUse)
            self.answered = Self.languages(answered)
            self.expected = Self.languages(expected)
        }

        static func languages(_ codes: String) -> [Language] {
            codes.split(separator: " ").compactMap { Language(rawValue: String($0)) }
        }

        var testDescription: String { "\(sentence) [\(Self.codes(inUse))]" }

        static func codes(_ languages: [Language]) -> String { languages.map(\.rawValue).joined(separator: " ") }
    }

    static let cases = addChinese + addOthers + removeChinese + removeOthers + onlyChinese + onlyOthers + replaceChinese + replaceOthers

    static let addChinese: [Case] = [
        Case("输入语言加上法语", "en zh", answered: "fr", expected: "en zh fr"),
        Case("再加一个韩语", "en zh", answered: "ko", expected: "en zh ko"),
        Case("我还想要打印地语", "en zh", answered: "en hi", expected: "en zh hi"),
        Case("法语也要", "en zh ko", answered: "en fr", expected: "en zh ko fr"),
        Case("加法语和印地语", "en zh ko", answered: "fr hi", expected: "en zh ko fr hi"),
        Case("帮我把印地语也加进来", "zh en fr ko", answered: "hi", expected: "zh en fr ko hi"),
        Case("我平时也会用韩文打字，加一下", "en zh", answered: "ko", expected: "en zh ko"),
        Case("输入语言多加个法文，其他的别动", "en zh ko", answered: "zh fr", expected: "en zh ko fr"),
        Case("輸入語言加上法文", "en zh", answered: "fr", expected: "en zh fr"),
        Case("再加韓文", "en zh", answered: "zh ko", expected: "en zh ko"),
        Case("我也要打印地語", "zh en fr ko", answered: "zh hi", expected: "zh en fr ko hi"),
        Case("還想要法文輸入", "en zh ko", answered: "fr", expected: "en zh ko fr"),
    ]

    static let addOthers: [Case] = [
        Case("add French", "en zh", answered: "fr", expected: "en zh fr"),
        Case("Add Korean to my input languages", "en zh", answered: "en ko", expected: "en zh ko"),
        Case("I also type in Hindi", "en zh ko", answered: "hi", expected: "en zh ko hi"),
        Case("can you add french and hindi too", "en zh ko", answered: "fr hi", expected: "en zh ko fr hi"),
        Case("I want to type Korean as well", "en zh", answered: "ko", expected: "en zh ko"),
        Case("Please enable Hindi input", "zh en fr ko", answered: "en hi", expected: "zh en fr ko hi"),
        Case("also French please", "en zh ko", answered: "en ko fr", expected: "en zh ko fr"),
        Case("入力言語にフランス語を追加して", "en zh", answered: "fr", expected: "en zh fr"),
        Case("韓国語も使いたい", "en zh", answered: "ko", expected: "en zh ko"),
        Case("입력 언어에 프랑스어를 추가해 줘", "en zh ko", answered: "ko fr", expected: "en zh ko fr"),
        Case("힌디어도 추가해 주세요", "zh en fr ko", answered: "hi", expected: "zh en fr ko hi"),
        Case("Füge Französisch hinzu", "en zh", answered: "fr", expected: "en zh fr"),
        Case("Ich möchte auch Koreanisch tippen", "en zh", answered: "ko", expected: "en zh ko"),
        Case("Ajoute le coréen", "en zh", answered: "ko", expected: "en zh ko"),
        Case("Je veux aussi écrire en hindi", "en zh ko", answered: "en hi", expected: "en zh ko hi"),
        Case("Añade el francés", "en zh ko", answered: "fr", expected: "en zh ko fr"),
        Case("También quiero escribir en coreano", "en zh", answered: "ko", expected: "en zh ko"),
        Case("Adicione o francês", "en zh", answered: "en fr", expected: "en zh fr"),
        Case("Também quero digitar em hindi", "zh en fr ko", answered: "hi", expected: "zh en fr ko hi"),
    ]

    static let removeChinese: [Case] = [
        Case("把韩语删掉", "en zh ko", answered: "en", expected: "en zh"),
        Case("去掉法语", "zh en fr ko", answered: "zh en", expected: "zh en ko"),
        Case("不要中文了", "en zh ko", answered: "en", expected: "en ko"),
        Case("输入语言里别要韩文了", "zh en fr ko", answered: "zh", expected: "zh en fr"),
        Case("删英文", "en zh ko", answered: "zh", expected: "zh ko"),
        Case("法语和韩语都删了吧", "zh en fr ko", answered: "zh", expected: "zh en"),
        Case("我不用韩语了，帮我移除", "en zh ko", answered: "zh", expected: "en zh"),
        Case("中文不要了", "en zh", answered: "en", expected: "en"),
        Case("把韓文刪掉", "en zh ko", answered: "zh", expected: "en zh"),
        Case("不要法文了", "zh en fr ko", answered: "zh ko", expected: "zh en ko"),
        Case("輸入語言拿掉英文", "zh en fr ko", answered: "zh fr", expected: "zh fr ko"),
        Case("移除中文", "en zh ko", answered: "ko", expected: "en ko"),
    ]

    static let removeOthers: [Case] = [
        Case("remove Korean", "en zh ko", answered: "en", expected: "en zh"),
        Case("Get rid of French", "zh en fr ko", answered: "zh en", expected: "zh en ko"),
        Case("drop Chinese from my input languages", "en zh ko", answered: "en", expected: "en ko"),
        Case("I don't need Korean anymore", "zh en fr ko", answered: "en zh", expected: "zh en fr"),
        Case("delete French and Korean", "zh en fr ko", answered: "en", expected: "zh en"),
        Case("please take English off the list", "en zh ko", answered: "zh", expected: "zh ko"),
        Case("I no longer type in Chinese, remove it", "en zh", answered: "en", expected: "en"),
        Case("韓国語を削除して", "en zh ko", answered: "en", expected: "en zh"),
        Case("フランス語はもういらない", "zh en fr ko", answered: "en zh", expected: "zh en ko"),
        Case("중국어는 빼 줘", "en zh ko", answered: "ko", expected: "en ko"),
        Case("프랑스어를 삭제해 줘", "zh en fr ko", answered: "ko en", expected: "zh en ko"),
        Case("Entferne Koreanisch", "en zh ko", answered: "en", expected: "en zh"),
        Case("Ich brauche kein Französisch mehr", "zh en fr ko", answered: "zh en", expected: "zh en ko"),
        Case("Supprime le coréen", "zh en fr ko", answered: "fr en", expected: "zh en fr"),
        Case("Je n'ai plus besoin du chinois", "en zh ko", answered: "en", expected: "en ko"),
        Case("Quita el coreano", "en zh ko", answered: "zh", expected: "en zh"),
        Case("Ya no necesito el francés", "zh en fr ko", answered: "zh", expected: "zh en ko"),
        Case("Remova o coreano", "en zh ko", answered: "en", expected: "en zh"),
        Case("Não preciso mais do chinês", "en zh ko", answered: "ko", expected: "en ko"),
    ]

    static let onlyChinese: [Case] = [
        Case("只留英文", "en zh ko", answered: "en", expected: "en"),
        Case("我只用中文和英文", "zh en fr ko", answered: "zh", expected: "zh en"),
        Case("输入语言只要中文", "en zh", answered: "zh", expected: "zh"),
        Case("只保留英文和韩文，其他都不要", "zh en fr ko", answered: "en", expected: "en ko"),
        Case("就用英文打字", "en zh", answered: "en", expected: "en"),
        Case("输入只用法语", "en zh ko", answered: "fr", expected: "fr"),
        Case("除了中文，别的都删掉", "zh en fr ko", answered: "zh", expected: "zh"),
        Case("只留中文", "en zh ko", answered: "zh", expected: "zh"),
        Case("只留中文和英文", "en zh ko", answered: "en", expected: "en zh"),
        Case("輸入語言只要英文", "en zh", answered: "en", expected: "en"),
        Case("我只用中文跟韓文打字", "zh en fr ko", answered: "ko", expected: "zh ko"),
        Case("只保留法文", "zh en fr ko", answered: "fr", expected: "fr"),
    ]

    static let onlyOthers: [Case] = [
        Case("only English", "en zh ko", answered: "en", expected: "en"),
        Case("I only type in English and Chinese", "zh en fr ko", answered: "en", expected: "zh en"),
        Case("just Chinese please", "en zh", answered: "zh", expected: "zh"),
        Case("Keep only Korean and English", "en zh ko", answered: "ko", expected: "en ko"),
        Case("just French and Korean, nothing else", "zh en fr ko", answered: "fr", expected: "fr ko"),
        Case("I only want to type in Hindi", "en zh ko", answered: "hi", expected: "hi"),
        Case("Remove everything except English", "zh en fr ko", answered: "en", expected: "en"),
        Case("入力言語は英語だけにして", "en zh ko", answered: "en", expected: "en"),
        Case("中国語と英語だけ残して", "zh en fr ko", answered: "zh", expected: "zh en"),
        Case("영어만 남겨 줘", "en zh ko", answered: "en", expected: "en"),
        Case("한국어와 영어만 쓸래", "zh en fr ko", answered: "ko", expected: "en ko"),
        Case("Nur Englisch", "en zh", answered: "en", expected: "en"),
        Case("Ich tippe nur auf Englisch und Chinesisch", "zh en fr ko", answered: "en", expected: "zh en"),
        Case("Seulement le français et l'anglais", "zh en fr ko", answered: "fr", expected: "en fr"),
        Case("Garde uniquement l'anglais", "en zh ko", answered: "en", expected: "en"),
        Case("Solo inglés", "en zh", answered: "en", expected: "en"),
        Case("Deja solo el chino y el inglés", "zh en fr ko", answered: "zh", expected: "zh en"),
        Case("Só inglês", "en zh ko", answered: "en", expected: "en"),
        Case("Mantenha apenas o chinês e o coreano", "en zh ko", answered: "zh", expected: "zh ko"),
    ]

    static let replaceChinese: [Case] = [
        Case("把韩语换成法语", "en zh ko", answered: "fr", expected: "en zh fr"),
        Case("中文改成韩文", "en zh", answered: "ko", expected: "en ko"),
        Case("用印地语代替法语", "zh en fr ko", answered: "zh hi", expected: "zh en ko hi"),
        Case("输入语言里的英文换成法文", "en zh ko", answered: "zh fr", expected: "zh ko fr"),
        Case("韩语不要了，换成印地语", "zh en fr ko", answered: "hi", expected: "zh en fr hi"),
        Case("删掉韩语，加上法语", "en zh ko", answered: "en fr", expected: "en zh fr"),
        Case("把中文替换成法语", "en zh", answered: "fr", expected: "en fr"),
        Case("把韓文換成法文", "en zh ko", answered: "en fr", expected: "en zh fr"),
        Case("用韓文取代中文", "en zh", answered: "ko", expected: "en ko"),
        Case("法文改成印地語", "zh en fr ko", answered: "hi", expected: "zh en ko hi"),
    ]

    static let replaceOthers: [Case] = [
        Case("replace Korean with French", "en zh ko", answered: "fr", expected: "en zh fr"),
        Case("Swap Chinese for Korean", "en zh", answered: "ko", expected: "en ko"),
        Case("I want Hindi instead of French", "zh en fr ko", answered: "en hi", expected: "zh en ko hi"),
        Case("use French instead of Chinese", "en zh ko", answered: "fr ko", expected: "en ko fr"),
        Case("Remove Korean and add Hindi", "zh en fr ko", answered: "hi", expected: "zh en fr hi"),
        Case("change English to French", "en zh ko", answered: "fr", expected: "zh ko fr"),
        Case("switch out Korean for Hindi", "en zh ko", answered: "zh hi", expected: "en zh hi"),
        Case("韓国語をフランス語に変えて", "en zh ko", answered: "fr", expected: "en zh fr"),
        Case("중국어 대신 프랑스어를 쓸래", "en zh ko", answered: "fr", expected: "en ko fr"),
        Case("Ersetze Koreanisch durch Französisch", "en zh ko", answered: "en fr", expected: "en zh fr"),
        Case("Hindi statt Französisch", "zh en fr ko", answered: "hi", expected: "zh en ko hi"),
        Case("Remplace le chinois par le coréen", "en zh", answered: "ko", expected: "en ko"),
        Case("Cambia el coreano por el francés", "en zh ko", answered: "fr", expected: "en zh fr"),
        Case("Troque o coreano pelo francês", "en zh ko", answered: "zh fr", expected: "en zh fr"),
    ]

    func languages(after item: Case) async throws -> [Language] {
        var config = Config.default
        config.inputLanguages = item.inUse
        config.defaultInput = item.inUse.first ?? .english
        let value = item.answered.map { "\"\($0.rawValue)\"" }.joined(separator: ", ")
        let answer = #"{"changes": [{"key": "inputLanguages", "value": [\#(value)]}]}"#
        let service = AIConfigService(client: ChatClient(apple: AIConfigTests.GuidedStub(answer: answer)))
        let text = try await service.ask(item.sentence, context: .init(config: config)).text
        let change = try AIConfig.parse(text).changes.last { $0.key == .setting(.inputLanguages) }
        guard let change else { return item.inUse }
        guard case let .array(values) = change.value else { return [] }
        return values.compactMap { value in
            guard case let .string(code) = value else { return nil }
            return Language(rawValue: code)
        }
    }

    @Test(arguments: AIConfigLanguagesMatrixTests.cases)
    func onlyTheLanguagesAskedAboutChange(_ item: Case) async throws {
        let result = try await languages(after: item)
        #expect(
            Set(result) == Set(item.expected),
            "\(item.sentence): \(Case.codes(item.inUse)) → \(Case.codes(result)), expected \(Case.codes(item.expected))")
    }
}
