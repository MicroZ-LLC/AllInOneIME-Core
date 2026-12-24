import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct AIConfigMagicKeyTests {
    func env(chinese: Bool = false, typed: String = "") -> AIConfig.Environment {
        AIConfig.Environment(chinese: chinese, typedText: typed)
    }

    func preview(_ value: Any, config: Config = .default, env: AIConfig.Environment? = nil) throws -> Result<AIConfig.Preview, AIConfig.Failure> {
        let data = try JSONSerialization.data(withJSONObject: ["changes": [["key": "commandTrigger", "value": value]]])
        return AIConfig.preview(try AIConfig.parse(String(decoding: data, as: UTF8.self)), config: config, environment: env ?? self.env())
    }

    @Test func theMagicKeyIsItsOwnPartNotPrivacys() {
        let context = AIConfigPrompt.Context(config: .default)
        func parts(_ text: String) -> [AIConfigPrompt.Part] { AIConfigFit.relevance([text], context: context).parts }
        for sentence in ["use ~ as the magic key", "Use # as the Magic Key", "magic keys: #", "set commandTrigger to #", "把魔法键换成 #",
                         "魔法鍵改成 ~", "マジックキーを # に", "매직 키를 #로", "Magische Taste auf #", "touche magique #", "tecla mágica #"] {
            #expect(parts(sentence) == [.magicKey], "\(sentence): \(parts(sentence))")
        }
        #expect(parts("use # as the magic key and hide phone numbers") == [.magicKey, .privacy])
        #expect(parts("hide the API key") == [.privacy], "privacy's own key")
        #expect(!parts("magical keyboard").contains(.magicKey), "not inside other words")
    }

    @Test func alreadyTheMagicKeyIsAlreadySet() throws {
        var config = Config.default
        config.commandTrigger = "#"
        #expect(try preview("#", config: config, env: env(typed: "use # as the magic key")) == .failure(.alreadySet))
        #expect(try preview("#", config: config, env: env(typed: "candidates in a column")) == .failure(.unclearSetting))
    }

    @Test func pipeIsRefusedHereThoughAFileKeepsIt() throws {
        #expect(Config.commandTriggerProblem("|") == nil)
        #expect(Config.offeredCommandTriggerProblem("|") == .notOffered("|"))
        for symbol in Config.commandTriggers { #expect(Config.offeredCommandTriggerProblem(symbol) == nil, "\(symbol)") }
        #expect(Config.offeredCommandTriggerProblem("(") == .typingSymbol("(") && Config.offeredCommandTriggerProblem("ab") == .notASymbol)
        let ten = Config.commandTriggers.joined(separator: " ")
        #expect(Config.CommandTriggerProblem.notOffered("|").message(language: "en") == "| can't be chosen as the magic key any more. These work: \(ten)")
        #expect(Config.CommandTriggerProblem.notOffered("|").message(language: "zh-Hans") == "| 不能再选作魔法键了。可以用：\(ten)")
        let rows = AIConfig.check(try AIConfig.parse(#"{"changes": [{"key": "commandTrigger", "value": "|"}]}"#), config: .default,
                                  environment: env()).rows
        #expect(rows.map { $0.text(language: "en") } == ["✕ Magic key: | can't be chosen as the magic key any more. These work: \(ten)"])
    }

    @Test func aValueThatIsNotAStringIsNotASymbol() throws {
        let rows = AIConfig.check(try AIConfig.parse(#"{"changes": [{"key": "commandTrigger", "value": 35}]}"#), config: .default,
                                  environment: env(chinese: true)).rows
        #expect(rows.map(\.status) == [.refused(Config.CommandTriggerProblem.notASymbol.message(language: "zh-Hans"))])
    }

    @Test func theRequestsLineAndSchema() {
        var config = Config.default
        config.commandTrigger = "%"
        let full = AIConfigPrompt.settings(.init(config: config), compact: false).filter { $0.hasPrefix("commandTrigger:") }
        let line = "commandTrigger: the magic key, one symbol: typed at the start of a line, it opens the command list"
            + "; it replaces a key combination (magicChord, such as ⌥Space), which is set in Settings only"
        #expect(full == [line + ##" — one of "~", "!", "@", "#", "$", "%", "^", "&", "*", "+" — now "%""##], "\(full)")
        let compact = AIConfigPrompt.settings(.init(config: config), compact: true, scope: .init(parts: [.magicKey]))
        #expect(compact == [line + #" — now "%""#], "\(compact)")
        let schema = AIConfigPrompt.schema(.init(config: config), scope: .init(parts: [.magicKey]))
        let expected = GuidedSchema.object(name: "MagicKey", properties: [
            .init(name: "key", schema: .strings(name: "MagicKeyKey", ["commandTrigger"])),
            .init(name: "value", schema: .strings(name: "MagicKeySymbol", Config.commandTriggers)),
        ])
        #expect(String(describing: schema).contains(String(describing: expected)), "\(schema)")
    }

    @Test func theLineSaysWhichKeyCombinationIsSetNow() {
        var config = Config.default
        config.commandTrigger = "~"
        config.magicChord = KeyShortcut(keyCode: 0x31, modifiers: .option, name: "⌥Space")
        let line = "commandTrigger: the magic key, one symbol: typed at the start of a line, it opens the command list"
            + "; it replaces a key combination (magicChord, such as ⌥Space), which is set in Settings only"
        let combination = " — now the key combination ⌥␣"
        let full = AIConfigPrompt.settings(.init(config: config), compact: false).filter { $0.hasPrefix("commandTrigger:") }
        #expect(full == [line + ##" — one of "~", "!", "@", "#", "$", "%", "^", "&", "*", "+""## + combination], "\(full)")
        let compact = AIConfigPrompt.settings(.init(config: config), compact: true, scope: .init(parts: [.magicKey]))
        #expect(compact == [line + combination], "\(compact)")
        config.magicChord = nil
        let on = AIConfigPrompt.settings(.init(config: config), compact: true, scope: .init(parts: [.magicKey]))
        #expect(on == [line + #" — now "~""#], "\(on)")
    }

    @Test func itsLabels() {
        let english = AIConfig.Text(chinese: false), chinese = AIConfig.Text(chinese: true)
        #expect(english.label(.commandTrigger) == "Magic key" && chinese.label(.commandTrigger) == "魔法键")
        #expect(english.label(for: .commandTrigger("#")) == "Magic key")
        #expect(english.undone(skipped: [.commandTrigger("@")]) == "Undone; changed since, left as is: Magic key")
    }

    @Test func settingsShowsItAtOnceAfterApplyAndUndo() throws {
        let folder = TestScratch.temporary("ai-magic-key-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("config.json")
        try Data(#"{"inputLanguages": ["zh", "en"], "uiLanguage": "en"}"#.utf8).write(to: url)
        let store = SettingsStore(configURL: url)
        let service = SettingsService(store: store, platform: .mac, library: PluginLibrary(directory: folder.appendingPathComponent("plugins")),
                                      secrets: .inMemory())
        var changes = 0
        let observation = store.observe { if $0.contains(.config) { changes += 1 } }
        defer { observation.cancel() }
        #expect(service.document().field("commandTrigger")?.value == .string("@"))

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        guard case let .success(shown) = try preview("#", config: store.config) else { Issue.record("no preview"); return }
        let applied = try AIConfig.applying(shown.edits, at: url, now: now)
        store.reloadIfChanged()
        #expect(store.config.commandTrigger == "#" && changes == 1, "Settings reads \(store.config.commandTrigger)")
        #expect(service.document().field("commandTrigger")?.value == .string("#"), "the magic key card shows it")

        #expect((try? service.set("typeOut", to: .bool(true)).get()) != nil)
        #expect(try Config.load(from: url).commandTrigger == "#")

        let report = try #require(try AIConfig.undoing(applied, at: url, now: now))
        #expect(report.undone == 1 && report.skipped.isEmpty)
        store.reloadIfChanged()
        #expect(store.config.commandTrigger == "@" && service.document().field("commandTrigger")?.value == .string("@"))
        #expect(try Config.load(from: url).typeOut, "Undo leaves the other setting")

        let again = try AIConfig.applying(shown.edits, at: url, now: now)
        store.reloadIfChanged()
        #expect((try? service.set("commandTrigger", to: .string("!")).get()) != nil)
        let left = try #require(try AIConfig.undoing(again, at: url, now: now))
        #expect(left.undone == 0 && left.skipped == [.commandTrigger("@")])
        #expect(try Config.load(from: url).commandTrigger == "!", "Settings' pick kept")
    }

    @Test func undoBringsTheKeyCombinationAndTheOldCharacterBack() {
        var config = Config.default
        config.commandTrigger = "~"
        config.magicChord = KeyShortcut(keyCode: 0x31, modifiers: .option, name: "⌥Space")
        let before = config
        for symbol in ["#", "~"] {
            var changed = before
            let undo = AIConfig.apply([.commandTrigger(symbol)], to: &changed)
            #expect(changed.commandTrigger == symbol && changed.magicChord == nil && changed.commandTriggerOn)
            AIConfig.apply(undo, to: &changed)
            #expect(changed == before, "\(symbol): \(changed.commandTrigger), \(String(describing: changed.magicChord))")
        }
    }

    @Test func aKeyCombinationSetSinceTheChangeIsLeftAsItIs() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("aio-magic-undo-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        var config = Config.default
        config.commandTrigger = "~"
        config.magicChord = KeyShortcut(keyCode: 0x31, modifiers: .option, name: "⌥Space")
        try JSONEncoder().encode(config).write(to: url)
        let applied = try AIConfig.applying([.commandTrigger("#")], at: url)
        var since = try Config.load(from: url)
        #expect(since.magicChord == nil && since.commandTrigger == "#", "applying removed the combination")
        let newer = KeyShortcut(keyCode: 0x32, modifiers: .control, name: "⌃`")
        since.magicChord = newer
        try JSONEncoder().encode(since).write(to: url)
        let left = try #require(try AIConfig.undoing(applied, at: url))
        let now = try Config.load(from: url)
        #expect(left.undone == 0 && now.commandTrigger == "#" && now.magicChord == newer, "\(left)")
    }
}
