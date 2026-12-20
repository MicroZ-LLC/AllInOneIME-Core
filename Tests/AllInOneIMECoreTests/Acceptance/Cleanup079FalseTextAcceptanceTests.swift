import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct Cleanup079FalseTextAcceptanceTests {

    @Test func withAllInOneIMECloudTheFastAITheNoteDoesNotNameAutocomplete() async throws {
        try #require(!Autocomplete.offersCloud(.hosted), "the premise: autocomplete never asks AllInOneIME Cloud")
        let english = await withInterfaceLanguage("en") { (AIChoice.fallbackNote(.hosted), AIChoice.provider(.hosted).name) }
        #expect(english.0 == "What has to be fast (rewriting, translating) uses \(english.1).", "\(english.0)")
        let chinese = await withInterfaceLanguage("zh") { (AIChoice.fallbackNote(.hosted), AIChoice.provider(.hosted).name) }
        #expect(chinese.0 == "改写、翻译这些要快的，自动用「\(chinese.1)」。", "\(chinese.0)")
    }

    @Test(arguments: [Provider.anthropic, .gemini, .openai, .bedrock, .apple])
    func withAnotherFastAITheNoteIsAsToday(_ fast: Provider) async {
        let english = await withInterfaceLanguage("en") { (AIChoice.fallbackNote(fast), AIChoice.provider(fast).name) }
        #expect(english.0 == "What has to be fast (rewriting, translating, autocomplete) uses \(english.1).", "\(fast): \(english.0)")
        let chinese = await withInterfaceLanguage("zh") { (AIChoice.fallbackNote(fast), AIChoice.provider(fast).name) }
        #expect(chinese.0 == "改写、翻译、续写这些要快的，自动用「\(chinese.1)」。", "\(fast): \(chinese.0)")
    }

    @Test func withNoFastAITheNoteIsAsToday() async {
        let english = await withInterfaceLanguage("en") { AIChoice.fallbackNote(nil) }
        #expect(english == "With no faster AI, autocomplete is off, and rewriting and translating go to the CLI too, more slowly.")
        let chinese = await withInterfaceLanguage("zh") { AIChoice.fallbackNote(nil) }
        #expect(chinese == "没有更快的 AI：续写关闭，改写、翻译也走 CLI，会慢一些。")
    }

    @Test func notionsOtherMessagesAreAsToday() {
        #expect(NoteError.notionNotShared.message(language: "en") == "The Notion page isn't shared with your integration: ··· → Connections")
        #expect(NoteError.folderMissing(path: "/tmp/notes").message(language: "en") == "The notes folder is gone: choose it again in Settings")
        #expect(NoteError.folderMissing(path: "/tmp/notes").message(language: "zh-Hans") == "笔记文件夹不在了：在设置里重新选择")
        #expect(NoteError.notNotionLink.message(language: "zh-Hans") == "不是 Notion 链接")
    }

    @Test func noNotionMessageNamesPlugins() {
        let all: [NoteError] = [.folderMissing(path: "/tmp/notes"), .notionUnauthorized, .notionNotShared, .notionBusy, .notionRefused(code: "x"),
                                .notionDatabaseRefused, .notionTrouble(status: 500), .offline, .notionTimedOut(seconds: 15),
                                .notionNotSetUp, .notNotionLink]
        for error in all {
            for language in ["en", "zh-Hans"] {
                let text = error.message(language: language)
                #expect(!text.contains("Plugins") && !text.contains("插件") && !text.contains("设置 → 命令 →"), "\(error), \(language): \(text)")
            }
        }
    }

    func accessibilityLines(trigger: String, chinese: Bool) -> [String] {
        var facts = Doctor.Facts()
        var config = Config.default
        config.commandTrigger = trigger
        facts.config = config
        facts.accessibility = .denied
        let found = UIText.$scopedCommandTrigger.withValue(trigger) {
            Doctor.findings(facts, chinese: chinese).filter { $0.area == .permissions && $0.status != .ok }
        }
        return (found.first?.detail ?? "").components(separatedBy: "\n")
    }

    @Test func troubleshootNamesTheCommandsWithTheMagicKey() {
        let english = accessibilityLines(trigger: "~", chinese: false)
        #expect(english.contains("• in Chrome and apps like Slack or VS Code, ~ commands may not read the selection, and ⌃V may not open clipboard history"),
                "\(english)")
        #expect(english.contains("• ~agent and ~reply can't take the Chrome page along"), "\(english)")
        let chinese = accessibilityLines(trigger: "~", chinese: true)
        #expect(chinese.contains("• 在 Chrome 和 Slack、VS Code 这类 App 里，~ 命令可能读不到选中的文字，⌃V 也可能打不开剪贴板历史"), "\(chinese)")
        #expect(chinese.contains("• ~agent 和 ~reply 带不上 Chrome 里的网页"), "\(chinese)")
        for line in english + chinese {
            #expect(!line.contains("@"), "a line still says \"@\" with the Magic key \"~\": \(line)")
        }
        let changed = zip(accessibilityLines(trigger: "@", chinese: false), english).filter { $0 != $1 }
        #expect(changed.count == 2, "the two lines that name commands follow the Magic key: \(changed)")
    }

    @Test func troubleshootsOtherLinesAreAsToday() {
        for chinese in [false, true] {
            let at = accessibilityLines(trigger: "@", chinese: chinese)
            let tilde = accessibilityLines(trigger: "~", chinese: chinese)
            #expect(at.count == 11 && tilde.count == at.count, "\(at)")
            #expect(at.filter { $0.contains("@") }.count == 2, "\(at)")
            for (with, without) in zip(at, tilde) where with != without {
                #expect(with.replacingOccurrences(of: "@", with: "~") == without, "\(with) / \(without)")
            }
        }
        let english = accessibilityLines(trigger: "@", chinese: false)
        #expect(english.contains("• @agent and @reply can't take the Chrome page along"), "\(english)")
    }

    static let oldHints = [
        "zh-Hans": "在输入框开头打 @，可以看到全部指令", "en": "Type @ at the start of a text field to see every command",
        "zh-Hant": "在輸入框開頭打 @，可以看到全部指令", "ja": "入力欄の先頭で @ を打つと、すべてのコマンドが表示されます",
        "ko": "입력란 맨 앞에 @를 입력하면 모든 명령을 볼 수 있어요", "de": "Tippe @ am Anfang eines Textfelds, um alle Befehle zu sehen",
        "fr": "Tapez @ au début d’un champ de texte pour voir toutes les commandes",
        "es": "Escribe @ al principio de un campo de texto para ver todos los comandos",
        "pt-BR": "Digite @ no início de um campo de texto para ver todos os comandos",
    ]

    func weekHint(_ language: String) -> String? {
        WeekStatsText(WeekStats(salt: Data(repeating: 0x5A, count: 32)).snapshot(for: .current), language: language).commandHint
    }

    @Test func thisWeeksHintSaysTheStartOfALine() {
        #expect(weekHint("en") == "Type @ at the start of a line to see every command", "\(String(describing: weekHint("en")))")
        #expect(weekHint("zh-Hans") == "在行首打 @，可以看到全部命令", "\(String(describing: weekHint("zh-Hans")))")
        for (language, old) in Self.oldHints.sorted(by: { $0.key < $1.key }) {
            let hint = weekHint(language)
            #expect(hint != nil && hint != old, "\(language): still 0.7.8's \"\(old)\"")
            #expect(hint?.contains("@") == true, "\(language): \(String(describing: hint))")
        }
    }

    @Test func theJargonTemplateNoLongerNamesTheRemovedStyle() {
        let template = UIText.$scopedLanguage.withValue("zh-Hans") { JargonLibrary.template }
        let lines = template.components(separatedBy: "\n")
        #expect(!template.contains("改写风格"), "\(template)")
        #expect(lines.first == "# AllInOneIME 黑话库：每行一个词，后面可以加解释，用「：」「=」或 Tab 隔开。# 开头的行会被忽略。")
        for line in ["# 例：", "# bandwidth：精力、时间", "# 抓手：着力点"] { #expect(lines.contains(line), "\(line)") }
    }

    static let catalogURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/Localizable.xcstrings")
    static let others = ["de", "es", "fr", "ja", "ko", "pt-BR", "zh-Hant"]

    static func strings() throws -> [String: [String: Any]] {
        let root = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: catalogURL)) as? [String: Any])
        let strings = try #require(root["strings"] as? [String: Any])
        return strings.compactMapValues { $0 as? [String: Any] }
    }

    static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: #"%(\d+\$)?(@|lld|ld|d)"#, with: "%@", options: .regularExpression)
    }

    static func entry(_ english: String, in strings: [String: [String: Any]]) -> [String: Any]? {
        strings.first { plain($0.key) == plain(english) && $0.value["extractionState"] as? String != "stale" }?.value
    }

    static func translations(_ entry: [String: Any]) -> [String: String] {
        (entry["localizations"] as? [String: Any] ?? [:]).compactMapValues {
            (($0 as? [String: Any])?["stringUnit"] as? [String: Any])?["value"] as? String
        }
    }

    @Test func theChangedKeysAreReplacedAndTranslated() throws {
        let strings = try Self.strings()
        let changed: [(old: String?, new: String, chinese: String)] = [
            (nil, "What has to be fast (rewriting, translating) uses %@.", "改写、翻译这些要快的，自动用「%@」。"),
        ]
        for (old, new, chinese) in changed {
            if let old { #expect(Self.entry(old, in: strings) == nil, "the old key is still in the catalog: \(old)") }
            guard let entry = Self.entry(new, in: strings) else {
                Issue.record("no catalog entry for \"\(new)\"")
                continue
            }
            #expect((entry["comment"] as? String).map(Self.plain) == Self.plain(chinese), "\(new): its Chinese is \(entry["comment"] ?? "none")")
            let translated = Self.translations(entry)
            for language in Self.others {
                #expect(!(translated[language] ?? "").isEmpty, "\(new): no \(language) translation")
            }
            #expect(!translated.values.contains { $0.contains("Plugins") || $0.contains("autocomplete") }, "\(new): \(translated)")
        }
        let kept = try #require(Self.entry("What has to be fast (rewriting, translating, autocomplete) uses %@.", in: strings))
        #expect(Self.others.allSatisfy { !(Self.translations(kept)[$0] ?? "").isEmpty })
    }
}
