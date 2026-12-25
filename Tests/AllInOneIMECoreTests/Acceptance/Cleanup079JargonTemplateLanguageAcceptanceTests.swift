import Foundation
import Testing
@testable import AllInOneIMECore

struct Cleanup079JargonTemplateLanguageAcceptanceTests {
    static let today = """
        # AllInOneIME 黑话库：每行一个词，后面可以加解释，用「：」「=」或 Tab 隔开。# 开头的行会被忽略。
        # @improve 用默认提示词，或提示词里提到「黑话」时，这里的词会发给 AI，模型会优先用它们。
        # 例：
        # bandwidth：精力、时间
        # 抓手：着力点

        """

    static let shippedBefore = """
        # AllInOneIME 黑话库：每行一个词，后面可以加解释，用「：」「=」或 Tab 隔开。# 开头的行会被忽略。
        # @improve 的提示词里提到「黑话」时，模型会优先用这里的词。
        # 例：
        # bandwidth：精力、时间
        # 抓手：着力点

        """

    static func template(_ language: String, _ trigger: String) -> String {
        UIText.$scopedLanguage.withValue(language) {
            UIText.$scopedCommandTrigger.withValue(trigger) { JargonLibrary.template }
        }
    }

    static func instruction(_ template: String) -> String? {
        template.components(separatedBy: "\n").first { $0.contains("improve") }
    }

    static func hasChinese(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) || (0x3400...0x4DBF).contains($0.value) }
    }

    @Test func inEnglishWithASemicolonTheInstructionIsEnglishAndNamesSemicolonImprove() throws {
        let template = Self.template("en", ";")
        let line = try #require(Self.instruction(template), "no line names the command: \(template)")
        #expect(line.contains(";improve") && !line.contains("@"), "the line doesn't name ;improve: \(line)")
        #expect(!Self.hasChinese(line), "the English template's instruction is in Chinese: \(line)")
    }

    @Test(arguments: ["@", ";"])
    func inEnglishTheInstructionSaysTheTermsGoToTheAIWithTheDefaultPrompt(_ trigger: String) throws {
        let line = try #require(Self.instruction(Self.template("en", trigger)))
        #expect(line == "# These terms go to the AI with \(trigger)improve's default prompt, or with one that mentions jargon; the model prefers them.")
        #expect(line.contains("AI") && line.contains("default prompt"), "the disclosure is gone: \(line)")
    }

    @Test(arguments: ["@", ";"])
    func inSimplifiedChineseTheInstructionSaysTheTermsGoToTheAIWithTheDefaultPrompt(_ trigger: String) throws {
        let line = try #require(Self.instruction(Self.template("zh-Hans", trigger)))
        #expect(line.contains("\(trigger)improve"), "the line doesn't name \(trigger)improve: \(line)")
        #expect(line.contains("发给 AI") && line.contains("默认提示词"), "the disclosure is gone: \(line)")
    }

    @Test func inGermanWithASemicolonTheInstructionIsTheCatalogsGerman() throws {
        let english = try #require(Self.instruction(Self.template("en", "@")), "the premise: the English template's line")
        let filled = { (key: String) in key.replacingOccurrences(of: "%@", with: "@").replacingOccurrences(of: "%%", with: "%") }
        let german = CatalogLookupForTests.tables["de"] ?? [:]
        let key = german.keys.filter { filled($0).contains("improve") && english.contains(filled($0)) }.max { $0.count < $1.count }
        let found = try #require(key, "the catalog has no German translation of the instruction's English \"\(english)\"")
        let translation = try #require(german[found])
        CatalogLookupForTests.serve([found], in: ["de"])

        let template = Self.template("de", ";")
        let line = try #require(Self.instruction(template), "no line names the command in German: \(template)")
        #expect(line.contains(";improve") && !line.contains("@"), "the German line doesn't name ;improve: \(line)")
        #expect(!Self.hasChinese(line), "the German template's instruction is in Chinese: \(line)")
        #expect(line != Self.instruction(Self.template("en", ";")), "the German template's instruction is the English: \(line)")
        let piece = translation.components(separatedBy: "%@").flatMap { $0.components(separatedBy: "@") }
            .map { $0.trimmingCharacters(in: .whitespaces) }.max { $0.count < $1.count } ?? ""
        #expect(!piece.isEmpty && line.contains(piece), "the German line isn't the catalog's \"\(translation)\": \(line)")
    }

    @Test func inSimplifiedChineseWithAtTheTemplateIsTodaysByteForByte() {
        let template = Self.template("zh-Hans", "@")
        #expect(Array(template.utf8) == Array(Self.today.utf8), "the Chinese template changed:\n\(template)")
    }

    @Test(arguments: [("zh-Hans", "@"), ("zh-Hans", ";"), ("en", "@"), ("en", ";"), ("de", ";"), ("ja", "~")])
    func theTemplateIsAnEmptyList(_ language: String, _ trigger: String) {
        let template = Self.template(language, trigger)
        #expect(JargonLibrary.parse(template).isEmpty, "\(language) \(trigger): entries in the template: \(JargonLibrary.parse(template))")
        let lines = template.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        #expect(lines.allSatisfy { $0.trimmingCharacters(in: .whitespaces).hasPrefix("#") }, "\(language): a line that isn't a comment: \(lines)")
    }

    @Test(arguments: [shippedBefore, today])
    func anExistingListIsNeverRewritten(_ template: String) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("cleanup079-jargon-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("jargon.txt")
        let mine = Data((template + "bandwidth：精力、时间\n").utf8)
        try mine.write(to: url)
        let old = Date(timeIntervalSince1970: 1_700_000_000)
        try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: url.path)
        let entries = UIText.$scopedLanguage.withValue("en") {
            UIText.$scopedCommandTrigger.withValue(";") { () -> [JargonEntry] in
                _ = JargonLibrary.template
                return JargonLibrary.load(from: url)
            }
        }
        #expect(entries == [JargonEntry(term: "bandwidth", meaning: "精力、时间")])
        #expect(try Data(contentsOf: url) == mine, "the list was rewritten")
        let date = try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
        #expect(date == old, "the list was written (modified \(String(describing: date)))")
    }
}
