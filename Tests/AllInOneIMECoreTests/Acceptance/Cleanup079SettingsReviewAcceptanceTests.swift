import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct Cleanup079SettingsReviewAcceptanceTests {
    static let languages = InterfaceLanguage.builtIn + Cleanup079FalseTextAcceptanceTests.others

    func windowsDocument(_ language: String) async throws -> SettingsDocument {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("cleanup079-review8-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("config.json")
        try Data(#"{"uiLanguage": "\#(InterfaceLanguage.setting(for: language))"}"#.utf8).write(to: url)
        let library = PluginLibrary(directory: folder.appendingPathComponent("plugins", isDirectory: true))
        let service = SettingsService(store: SettingsStore(configURL: url), platform: .windows, library: library, secrets: .inMemory())
        return await withInterfaceLanguage(language) { service.document() }
    }

    static func notesName(_ title: String) -> String {
        let cut = title.firstIndex { $0 == "(" || $0 == "（" } ?? title.endIndex
        return title[..<cut].trimmingCharacters(in: .whitespaces)
    }

    static let pointingAtNotes: [NoteError] = [.notionUnauthorized, .notionNotSetUp, .notionDatabaseRefused]

    static func goesStraight(_ message: String, to notes: String) -> Bool {
        let steps = message.components(separatedBy: "→").dropFirst()
        return steps.count == 1 && steps.first?.trimmingCharacters(in: .whitespaces).hasPrefix(notes) == true
    }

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

    let at = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)
    let tab = KeyEvent(keyCode: VirtualKey.tab, characters: "\t")

    @Test func theJargonTemplatePromisesNoExplanationThePanelDoesNotShow() throws {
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
        let promise = JargonLibrary.template.components(separatedBy: "\n").filter { $0.contains("候选") }
        #expect(panelExplains || promise.isEmpty,
                "the template promises what the panel doesn't show (no \"\(meaning)\" in the @improve panel): \(promise)")
    }

    @Test func troubleshootNamesTheCommandsWithTheConfigsMagicKey() {
        var facts = Doctor.Facts()
        var config = Config.default
        config.commandTrigger = "~"
        facts.config = config
        facts.accessibility = .denied
        for language in ["en", "zh-Hans"] {
            let lines = UIText.$scopedCommandTrigger.withValue("@") {
                Doctor.findings(facts, language: language).filter { $0.area == .permissions && $0.status != .ok }
            }.first.map { ($0.detail ?? "").components(separatedBy: "\n") } ?? []
            let named = lines.filter { $0.contains("agent") || $0.contains("Slack") }
            #expect(named.count == 2 && named.allSatisfy { !$0.contains("@") && $0.contains("~") },
                    "\(language): the lines don't name the commands with the config's \"~\": \(named)")
        }
    }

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
        #expect(translated["zh-Hant"] == "在行首打 @，可以看到全部指令", "zh-Hant: \(translated["zh-Hant"] ?? "none")")
    }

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
