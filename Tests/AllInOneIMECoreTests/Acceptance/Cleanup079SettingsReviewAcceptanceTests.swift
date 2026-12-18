import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests asked for by the automatic review of PR #8 (the settings and help texts of the UI cleanup of 0.7.9,
// round 1b), written by a separate agent (AGENTS.md rules 11 and 20): each is a reproduction that fails on the PR's
// branch for the reason the review gives. The implementer never edits this file; if a test looks wrong, say so in the PR.
// (Cleanup079ReviewAcceptanceTests.swift is another review's, of PR #339.)
//
// 1. Notion's messages name the Notes settings where every shell has them. Windows' window draws the settings document's
//    sections as they are, and there Notes ("notes", "Notes (@note)") is a section of its own, at the top: a message that
//    says "Settings → Commands → Notes" sends a Windows user to a place that isn't there. The settings document tells
//    nothing of the Mac's pages, so the test reads the Windows document (the one place the core says where a section is):
//    in each interface language, the message's path has one step, and that step is the Notes section's name (its title
//    without the "(@note)" after it), as that language's Windows document titles it (English and Simplified Chinese,
//    through the product), or the catalog translates it (the 7 others: the core's tests have no translations installed).
// 2. The template of a new jargon file promises nothing the panel doesn't show: today the line says the candidates explain
//    the terms used ("候选里会注明用到的词是什么意思"), and an @improve conversation's panel doesn't show a term's meaning
//    (`JargonLibrary.annotation` is only drawn on a legacy jargon rewrite row). Either fix passes: the promise taken out of
//    the template, or the panel showing the meaning.
// 3. Troubleshoot's "Accessibility isn't allowed" names the commands with the Magic key of the config it checks
//    (`Doctor.Facts.config`), not the interface's ambient one: a config with "~" while the interface still has "@".
// 5. This Week's hint goes through the String Catalog (`InterfaceWords.tr`): the catalog holds its English key, live, with
//    the Chinese as its comment and a translation in each of the 7 other languages, and the hint in each interface
//    language is the catalog's text through `InterfaceWords.tr`.
// Claim 4 (key-names.py and Unicode normalization) and 6 (the collision tests' write) are in
// Cleanup079KeyNamesAcceptanceTests.swift.
//
// What this changes of earlier acceptance tests (the same author role, the spec's rows superseded by the review):
// Cleanup079FalseTextAcceptanceTests no longer asserts the exact "Settings → Commands → Notes" texts (rows 2, 3, 3b) nor
// the jargon template's line with the promise (row 10).
struct Cleanup079SettingsReviewAcceptanceTests {
    /// The interface languages the catalog translates: the built-in two, then the 7 others.
    static let languages = InterfaceLanguage.builtIn + Cleanup079FalseTextAcceptanceTests.others

    // MARK: - 1. Notion's messages: the Notes section without a parent

    func windowsDocument(_ language: String) async throws -> SettingsDocument {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("cleanup079-review8-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("config.json")
        // The document's language is the config's `uiLanguage` (else the system's: `SettingsService`'s interfaceLanguage),
        // so it is set here: the test doesn't depend on this computer's language.
        try Data(#"{"uiLanguage": "\#(InterfaceLanguage.setting(for: language))"}"#.utf8).write(to: url)
        let library = PluginLibrary(directory: folder.appendingPathComponent("plugins", isDirectory: true))
        let service = SettingsService(store: SettingsStore(configURL: url), platform: .windows, library: library, secrets: .inMemory())
        return await withInterfaceLanguage(language) { service.document() }
    }

    /// The Notes section's name in a section title ("Notes (@note)", "笔记（@note）"): without the "(@note)" after it.
    static func notesName(_ title: String) -> String {
        let cut = title.firstIndex { $0 == "(" || $0 == "（" } ?? title.endIndex
        return title[..<cut].trimmingCharacters(in: .whitespaces)
    }

    static let pointingAtNotes: [NoteError] = [.notionUnauthorized, .notionNotSetUp, .notionDatabaseRefused]

    /// Whether `message` goes straight to the Notes section `notes`: "Settings → Notes …", one step.
    static func goesStraight(_ message: String, to notes: String) -> Bool {
        let steps = message.components(separatedBy: "→").dropFirst()
        return steps.count == 1 && steps.first?.trimmingCharacters(in: .whitespaces).hasPrefix(notes) == true
    }

    /// English and Simplified Chinese, through the product: the message (`NoteError.message`) against the Notes section's
    /// title in the Windows settings document of the same language.
    @Test(arguments: InterfaceLanguage.builtIn)
    func notionsMessagesNameTheNotesSectionWithoutAParent(language: String) async throws {
        let document = try await windowsDocument(language)
        let title = try #require(document.sections.first { $0.id == "notes" }?.title, "the premise: \(language)'s Windows document has Notes")
        let notes = Self.notesName(title)
        for error in Self.pointingAtNotes {
            let message = error.message(language: language)
            #expect(Self.goesStraight(message, to: notes),
                    "\(language), \(error): \"\(message)\" doesn't go straight to \"\(notes)\" (the Windows document's section)")
        }
    }

    /// The 7 other languages, from the catalog: the core's tests have no translations installed (`InterfaceText.lookup`;
    /// the shells install them), so `message(language:)` and the document say English there. Each message's English (its
    /// catalog key) has a translation that goes straight to the catalog's translation of the section title
    /// "Notes (@note)" in that language.
    @Test func notionsMessagesTranslationsNameTheNotesSectionWithoutAParent() throws {
        let strings = try Cleanup079FalseTextAcceptanceTests.strings()
        let titles = Cleanup079FalseTextAcceptanceTests.translations(try #require(strings["Notes (@note)"], "the premise: the section title's entry"))
        for error in Self.pointingAtNotes {
            let key = error.message(language: "en")
            let translated = Cleanup079FalseTextAcceptanceTests.entry(key, in: strings).map(Cleanup079FalseTextAcceptanceTests.translations) ?? [:]
            for language in Cleanup079FalseTextAcceptanceTests.others {
                let title = try #require(titles[language], "the premise: \"Notes (@note)\" in \(language)")
                let notes = Self.notesName(title)
                let message = translated[language] ?? "no translation of \"\(key)\""
                #expect(Self.goesStraight(message, to: notes), "\(language), \(error): \"\(message)\" doesn't go straight to \"\(notes)\"")
            }
        }
    }

    // MARK: - 2. The jargon template promises nothing the panel doesn't show

    let at = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)
    let tab = KeyEvent(keyCode: VirtualKey.tab, characters: "\t")

    @Test func theJargonTemplatePromisesNoExplanationThePanelDoesNotShow() throws {
        // "@improve" Tab "hello" ⏎, answered with a version that uses a term of the user's list.
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        c.setInputMode(.english)
        c.commands = Command.catalog([])
        _ = c.handleKeyDown(at)
        for ch in "improve" { _ = c.handleKeyDown(k(String(ch))) }
        _ = c.handleKeyDown(tab)
        for ch in "hello" { _ = c.handleKeyDown(k(String(ch))) }
        let id = c.handleKeyDown(enterKey).effects.lazy.compactMap { effect -> Int? in
            if case let .startRefine(_, id) = effect { return id }
            return nil
        }.first
        try #require(c.isAIChat, "the premise: @improve's conversation: \(c.draft)")
        _ = c.receive(ConversionResult(versions: [CandidateLine("Let's circle back when I have bandwidth.")]), isFinal: true, id: id ?? 1)
        let meaning = "精力、时间"
        let presenter = PanelPresenter(config: .default, language: "zh-Hans", terms: .mac,
                                       jargon: { [JargonEntry(term: "bandwidth", meaning: meaning)] })
        let model = presenter.model(for: c)
        try #require(String(describing: model).contains("circle back"), "the premise: the answer is in the panel: \(model)")
        let panelExplains = String(describing: model).contains(meaning)
        // A looser check, of the template's words (it is text for the user, nothing reads it): a line that speaks of the
        // candidates (候选) promises something of the panel.
        let promise = JargonLibrary.template.components(separatedBy: "\n").filter { $0.contains("候选") }
        #expect(panelExplains || promise.isEmpty,
                "the template promises what the panel doesn't show (no \"\(meaning)\" in the @improve panel): \(promise)")
    }

    // MARK: - 3. Troubleshoot's Magic key is the config's

    @Test func troubleshootNamesTheCommandsWithTheConfigsMagicKey() {
        var facts = Doctor.Facts()
        var config = Config.default
        config.commandTrigger = "~"
        facts.config = config
        facts.accessibility = .denied
        for language in ["en", "zh-Hans"] {
            // The interface's Magic key is still "@" (the settings just changed, or Doctor checks another config).
            let lines = UIText.$scopedCommandTrigger.withValue("@") {
                Doctor.findings(facts, language: language).filter { $0.area == .permissions && $0.status != .ok }
            }.first.map { ($0.detail ?? "").components(separatedBy: "\n") } ?? []
            let named = lines.filter { $0.contains("agent") || $0.contains("Slack") }
            #expect(named.count == 2 && named.allSatisfy { !$0.contains("@") && $0.contains("~") },
                    "\(language): the lines don't name the commands with the config's \"~\": \(named)")
        }
    }

    // MARK: - 5. This Week's hint through the catalog

    static let hintKey = "Type @ at the start of a line to see every command"

    @Test func theCatalogHoldsThisWeeksHintInEveryLanguage() throws {
        let strings = try Cleanup079FalseTextAcceptanceTests.strings()
        let entry = Cleanup079FalseTextAcceptanceTests.entry(Self.hintKey, in: strings)
        #expect(entry != nil, "no live catalog entry \"\(Self.hintKey)\"")
        guard let entry else { return }
        #expect(entry["comment"] as? String == "在行首打 @，可以看到全部命令", "its Chinese: \(entry["comment"] ?? "none")")
        let translated = Cleanup079FalseTextAcceptanceTests.translations(entry)
        for language in Cleanup079FalseTextAcceptanceTests.others {
            #expect(translated[language]?.contains("@") == true, "\(language): \(translated[language] ?? "no translation")")
        }
        // The addendum after the review of group B (Cleanup079FalseTextAcceptanceTests): zh-Hant keeps its word 指令.
        #expect(translated["zh-Hant"] == "在行首打 @，可以看到全部指令", "zh-Hant: \(translated["zh-Hant"] ?? "none")")
    }

    /// The hint is the catalog's text through the product's translation (`InterfaceWords.tr`): with the catalog's
    /// translations installed in the process's lookup (as a shell installs them; `CatalogLookupForTests` serves this one
    /// key, so the tests running alongside keep their English), the hint in each of the 7 other languages is that
    /// language's translation, which differs from the English. Chinese and English are the code's own.
    ///
    /// Addendum after the independent review of PR #8: this test used to compare two English fallbacks in the 7 languages
    /// (the core's tests install no translations), so a hint hard-coded in Chinese and English passed it.
    @Test func thisWeeksHintIsTheCatalogsTextInEachLanguage() throws {
        CatalogLookupForTests.serve([Self.hintKey], in: Set(Cleanup079FalseTextAcceptanceTests.others))
        let hint = { (language: String) in
            UIText.$scopedCommandTrigger.withValue("@") {
                WeekStatsText(WeekStats(salt: Data(repeating: 0x5A, count: 32)).snapshot(for: .current), language: language).commandHint
            }
        }
        #expect(hint("zh-Hans") == "在行首打 @，可以看到全部命令", "zh-Hans: \(hint("zh-Hans") ?? "none")")
        #expect(hint("en") == Self.hintKey, "en: \(hint("en") ?? "none")")
        for language in Cleanup079FalseTextAcceptanceTests.others {
            let translated = try #require(CatalogLookupForTests.tables[language]?[Self.hintKey], "\(language): no translation in the catalog")
            try #require(translated != Self.hintKey, "the premise: \(language)'s translation isn't the English")
            #expect(hint(language) == translated, "\(language): the hint \"\(hint(language) ?? "none")\", the catalog's \"\(translated)\"")
        }
    }
}
