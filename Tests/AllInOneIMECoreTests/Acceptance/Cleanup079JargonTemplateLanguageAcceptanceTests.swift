import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests asked for by the independent review of PR #8 (finding "New jargon-file instructions bypass
// localization", JargonLibrary.swift), written by a separate agent (AGENTS.md rules 11 and 20): the implementer never
// edits this file; if a test looks wrong, say so in the PR.
//
// The template written into a newly created jargon list (`JargonLibrary.template`; the Mac shell writes it when the user
// opens a list that isn't there yet, `SettingsWindow.openJargonFile`) has an instruction line hard-coded in Chinese that
// names a literal "@improve": a user with another interface language gets the Chinese sentence, and one whose Magic key
// isn't "@" sees the wrong key. Decided: the instruction goes through the interface-language lookup (`tr`, the String
// Catalog: `make strings`) and names the configured trigger.
//
// How it is seen, through the name the shell already uses: `JargonLibrary.template` is the template for the interface
// as it is when it is read (`UIText.language`, `UIText.commandTrigger`: here a test's own, `$scopedLanguage` and
// `$scopedCommandTrigger`), so the shell's call stays as it is.
// 1. English and ";": the instruction line (the line that names the command, "…improve") names ";improve", has no "@"
//    and no Chinese.
// 2. German and ";": the line is the catalog's German translation of the line's English, with ";" (the catalog's
//    translation is served to this test only: `CatalogLookupForTests`); no Chinese, not the English.
// 3. Must not change: Simplified Chinese and "@" give today's template byte for byte.
// 4. Must not change: the template parses as an empty list in each case (every line of it is a comment).
// 5. Must not change: an existing list is never rewritten by reading it in another language with another trigger: the
//    core never writes a list (only a new file gets the template, and the shell writes it `.withoutOverwriting`).
struct Cleanup079JargonTemplateLanguageAcceptanceTests {
    /// Today's template, as Simplified Chinese with "@" must keep it.
    static let today = """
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

    /// The template's line that names the command ("…improve…").
    static func instruction(_ template: String) -> String? {
        template.components(separatedBy: "\n").first { $0.contains("improve") }
    }

    static func hasChinese(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) || (0x3400...0x4DBF).contains($0.value) }
    }

    @Test func inEnglishWithASemicolonTheInstructionIsEnglishAndNamesSemicolonImprove() throws {
        // Fails today: the line is the Chinese "# @improve 的提示词里…" in every language, with "@".
        let template = Self.template("en", ";")
        let line = try #require(Self.instruction(template), "no line names the command: \(template)")
        #expect(line.contains(";improve") && !line.contains("@"), "the line doesn't name ;improve: \(line)")
        #expect(!Self.hasChinese(line), "the English template's instruction is in Chinese: \(line)")
    }

    @Test func inGermanWithASemicolonTheInstructionIsTheCatalogsGerman() throws {
        // Fails today: no catalog entry; the line is the Chinese one in German too.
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
        // The catalog's text: its longest piece between the placeholders and the "@" is in the line.
        let piece = translation.components(separatedBy: "%@").flatMap { $0.components(separatedBy: "@") }
            .map { $0.trimmingCharacters(in: .whitespaces) }.max { $0.count < $1.count } ?? ""
        #expect(!piece.isEmpty && line.contains(piece), "the German line isn't the catalog's \"\(translation)\": \(line)")
    }

    @Test func inSimplifiedChineseWithAtTheTemplateIsTodaysByteForByte() {
        // Must not change (passes today).
        let template = Self.template("zh-Hans", "@")
        #expect(Array(template.utf8) == Array(Self.today.utf8), "the Chinese template changed:\n\(template)")
    }

    @Test(arguments: [("zh-Hans", "@"), ("zh-Hans", ";"), ("en", "@"), ("en", ";"), ("de", ";"), ("ja", "~")])
    func theTemplateIsAnEmptyList(_ language: String, _ trigger: String) {
        // Must not change (passes today): every line of a new list is a comment.
        let template = Self.template(language, trigger)
        #expect(JargonLibrary.parse(template).isEmpty, "\(language) \(trigger): entries in the template: \(JargonLibrary.parse(template))")
        let lines = template.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        #expect(lines.allSatisfy { $0.trimmingCharacters(in: .whitespaces).hasPrefix("#") }, "\(language): a line that isn't a comment: \(lines)")
    }

    @Test func anExistingListIsNeverRewritten() throws {
        // Must not change (passes today): reading a list, in another language with another trigger, leaves its bytes.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("cleanup079-jargon-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("jargon.txt")
        let mine = Data((Self.today + "bandwidth：精力、时间\n").utf8)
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
