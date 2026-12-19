import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// Quality review 0.7.9, plan row 10 (7-G8, "FILE": a whole-object rewrite dropped fields, an edit not saved at quit):
/// every writer of config.json keeps what it does not own. This file is the shared rig of the three suites
/// `Quality079SettingsWriters*AcceptanceTests`: a rich config.json written by hand as raw JSON, the table of writers
/// (each through its own public entry point, as the shell calls it), and a JSON reader that tells every value apart
/// (a large integer beyond 2^53 from the float it would round to, `true` from 1).
///
/// The writers, from the code (every one goes through `Config.write` or `AIConfig.patchingFile`): Settings
/// (`SettingsStore`: a switch, an app's field, a provider's field, a preset AI command, a custom command, the hidden
/// words, the quit-time save, and `SettingsService.set` over the wire), `Config.change` (the input menu),
/// `EnglishWords.write` (words learned), the Assistant (`AIConfig.applying` and its undo), iCloud sync
/// (`ICloudSync.writeConfig` and a whole `ICloudSyncEngine` run), script extensions (`ExtensionSources`
/// quarantine and enable), the launch migrations (`Config.writeRenames`, `migrateGeminiCLISession`,
/// `writeRewriteStyleMigration`, `Doctor.removeRepeatedLanguages`) and `Config.writeIfMissing`.
enum Quality079SettingsWritersRig {
    /// An unknown value of every JSON type, odd keys too; put inside each object the product has.
    static let future = #"""
    { "s" : "x", "n" : 2.5, "whole" : 2.0, "big" : 9007199254740993, "t" : false, "z" : null, "a" : [ 1, [], {} ], "o" : { "p" : {} }, "未来" : "值", "" : "empty key" }
    """#

    /// The user's config.json, by hand. `{ROOT}`: the script extensions' folder of the test; `{DIR}`: config.json's folder.
    /// Known keys hold values the product reads but would not write so: 1000 tokens (read as today's default, 2000),
    /// 1 000 000 seconds and 500 minutes (clamped on read), 30.0 and 16.0 where it writes a whole number, the wrong type
    /// (`autocomplete`: "yes", `switchKey`: 7 …) and values this version doesn't know (`chineseCharacters`: "klingon").
    static let template = """
    {
      "//" : "a note the user keeps",
      "" : "a value under the empty key",
      "未来的键" : "未来的值",
      "TypeOut" : "differs from typeOut only in case",
      "futureString" : "later",
      "futureFraction" : 3.25,
      "futureWhole" : 2.0,
      "futureBig" : 9007199254740993,
      "futureNegativeBig" : -9007199254740993,
      "futureTrue" : true,
      "futureNull" : null,
      "futureArray" : [ 1, "two", null, false, { "x" : [] }, 9007199254740993 ],
      "futureObject" : FUTURE,
      "futureEmptyObject" : {},
      "futureEmptyArray" : [],
      "actionKey" : "laterKey",
      "anthropic" : { "model" : "claude-later", "futureField" : FUTURE },
      "appProfiles" : {
        "com.example.alpha" : { "noAI" : true, "//" : "why alpha has no AI", "NoAI" : "case twin", "futureField" : FUTURE, "futureBig" : 9007199254740993 },
        "com.example.beta" : { "translateAlways" : true, "futureBig" : 9007199254740993, "futureFraction" : 0.1, "futureWhole" : 1.0 },
        "COM.EXAMPLE.ALPHA" : { "futureField" : "another spelling of alpha" },
        "not a bundle id" : { "noAI" : true }
      },
      "autocomplete" : "yes",
      "candidateLayout" : "spiral",
      "checkForUpdates" : true,
      "chineseCharacters" : "klingon",
      "clipboardHistory" : "true",
      "clipboardHistoryLimit" : 30.0,
      "customCommands" : [
        { "name" : "alpha", "type" : "prompt", "prompt" : "do alpha", "futureField" : FUTURE },
        { "name" : "beta", "type" : "prompt", "prompt" : "do beta", "futureField" : "kept" },
        { "name" : "gamma", "type" : "laterType", "futureField" : 9007199254740993 }
      ],
      "extensionFolders" : [ "/Users/alex/extensions/mine", "{ROOT}/untrusted-clone" ],
      "extensionSources" : [ { "url" : "https://example.com/kept.git", "futureField" : FUTURE } ],
      "hiddenFromCommandList" : "notAList",
      "iCloudSync" : { "enabled" : true, "futureField" : FUTURE },
      "inputLanguages" : [ "zh", "en", "tlh", "zh" ],
      "jargonFile" : "{DIR}/jargon.txt",
      "maxTokens" : 1000,
      "menuBarIcon" : true,
      "openai" : { "baseURL" : "https://llm.example.com/v1", "model" : "m-1", "temperature" : 0.7, "futureField" : FUTURE },
      "outputLanguages" : [ "en", "zh", "en" ],
      "presetCommands" : { "improve" : { "futureField" : FUTURE }, "translate" : { "prompt" : "Translate it.", "futureField" : "kept" } },
      "questionBackend" : "geminiSession",
      "redaction" : { "enabled" : true, "emails" : true, "phones" : false, "cards" : true, "keys" : true, "ips" : false, "customWords" : [ "Alex Chen" ], "futureField" : FUTURE },
      "rewriteStyles" : [ "formal" ],
      "suggestions" : "on",
      "switchKey" : 7,
      "timeoutSeconds" : 1000000,
      "typeOut" : false,
      "typeOutMistakes" : false,
      "typeOutRate" : 16.0,
      "useSelection" : false,
      "voiceLimitMinutes" : 500
    }

    """

    static func rich(root: URL, dir: URL) -> String {
        template.replacingOccurrences(of: "FUTURE", with: future.trimmingCharacters(in: .whitespacesAndNewlines))
            .replacingOccurrences(of: "{ROOT}", with: root.path).replacingOccurrences(of: "{DIR}", with: dir.path)
    }

    /// A test's own folders and config.json (Mac A's of a two-Mac iCloud world when `sync`), the rich file in it.
    final class Place: @unchecked Sendable {
        let root: URL
        let url: URL
        let original: Data
        var world: ProbeWorld?
        var macA: ProbeMac?
        var macB: ProbeMac?
        var minute: Double = 0
        /// What the Assistant's undo row saw: its apply written, and how many edits the undo put back.
        var undoSawApply = false
        var undone = -1

        init(_ name: String, sync: Bool) throws {
            root = TestScratch.temporary("aio-q079-writers-\(name)-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            if sync {
                let world = ProbeWorld(), drive = world.drive("q079-writers")
                let a = ProbeMac("q079wA", in: world, drive: drive), b = ProbeMac("q079wB", in: world, drive: drive)
                (self.world, macA, macB, url) = (world, a, b, a.engine.configURL)
            } else {
                url = root.appendingPathComponent("config/config.json")
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            }
            original = Data(Quality079SettingsWritersRig.rich(root: root, dir: url.deletingLastPathComponent()).utf8)
            try original.write(to: url)
            if sync { probeTouch(url, pt(-60)) }
        }

        func file() throws -> Any { try JSONSerialization.jsonObject(with: Data(contentsOf: url)) }
    }

    struct Failed: Error, CustomStringConvertible { let description: String }

    // MARK: - The writers

    enum Writer: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case settingsSave, settingsAppProfile, settingsProvider, settingsPreset, settingsCommand, settingsHiddenWords
        case settingsQuitSave, settingsServiceSet, configChange, englishWordsWrite, aiConfigApplying, aiConfigApplyingApp
        case aiConfigUndo, iCloudWriteConfig, iCloudSyncRun, extensionQuarantine, extensionEnable, writeRenames
        case migrateGeminiCLISession, removeRepeatedLanguages, rewriteStyleMigration, writeIfMissing
        var testDescription: String { rawValue }

        var isSettings: Bool { rawValue.hasPrefix("settings") }

        /// The paths (prefixes) whose values the writer may change: what it owns. Everything else must come back as it was.
        var owns: [[String]] {
            switch self {
            case .settingsSave: return [["typeOut"]]
            case .settingsAppProfile: return [["appProfiles", "com.example.alpha", "typeOut"]]
            case .settingsProvider: return [["openai", "model"]]
            case .settingsPreset: return [["presetCommands", "translate", "prompt"], ["presetCommands", "translate", "name"],
                                          ["presetCommands", "translate", "summary"]]
            case .settingsCommand: return [["customCommands", "[1]", "prompt"]]
            case .settingsHiddenWords: return [["redaction", "customWords"]]
            case .settingsQuitSave: return [["typeOutMistakes"]]
            case .settingsServiceSet: return [["redaction", "phones"]]
            case .configChange: return [["menuBarIcon"]]
            case .englishWordsWrite: return [["englishWords"]]
            case .aiConfigApplying: return [["useSelection"]]
            case .aiConfigApplyingApp: return [["appProfiles", "com.example.alpha", "noAI"]]
            case .aiConfigUndo: return [["checkForUpdates"]]
            case .iCloudWriteConfig, .iCloudSyncRun: return [["maxTokens"]]
            case .extensionQuarantine: return [["extensionFolders"]]
            case .extensionEnable: return [["extensionFolders"], ["extensionSources", "[1]"]]
            case .writeRenames: return [["customCommands", "[1]", "name"]]
            case .migrateGeminiCLISession: return [["questionBackend"]]
            case .removeRepeatedLanguages: return [["inputLanguages"], ["outputLanguages"]]
            case .rewriteStyleMigration: return [["rewriteStyles"], ["presetCommands", "improve", "prompt"]]
            case .writeIfMissing: return []
            }
        }

        func owns(_ path: [String]) -> Bool { owns.contains { path.starts(with: $0) } }

        /// The writer started where a window or a run would read the file (a Settings window opened, an edit typed but
        /// not saved), and the write it then makes: run in between, another writer's change finds a stale copy.
        func start(_ place: Place) throws -> () throws -> Void {
            let url = place.url
            func store() -> SettingsStore { SettingsStore(configURL: url) }
            func saved(_ s: SettingsStore) throws { if let error = s.saveError { throw Failed(description: error) } }
            switch self {
            case .settingsSave:
                let s = store()
                return { s.config.typeOut = true; s.save(); try saved(s) }
            case .settingsAppProfile:
                let s = store()
                return { s.changeProfile("com.example.alpha") { $0.typeOut = true }; try saved(s) }
            case .settingsProvider:
                let s = store()
                return { s.setProviderField(.openai, \.model, to: "m-2"); try saved(s) }
            case .settingsPreset:
                let s = store()
                return { s.savePreset(.translate, name: "", summary: "", prompt: "Translate it, kindly."); try saved(s) }
            case .settingsCommand:
                let s = store()
                return {
                    s.refresh()
                    guard let shown = s.config.customCommands.first(where: { $0.name == "beta" }) else { return }
                    var edited = shown
                    edited.prompt = "do beta better"
                    s.saveCommand(edited, editing: "beta", shown: shown)
                    try saved(s)
                }
            case .settingsHiddenWords:
                let s = store()
                return { s.saveWords(field: "Alex Chen, Sam Lee", shown: ["Alex Chen"]); try saved(s) }
            case .settingsQuitSave:
                // The edit made while the window was open, never saved; the window's quit-time save runs at quit.
                let s = store()
                s.config.typeOutMistakes = true
                return { s.saveOnQuit()() }
            case .settingsServiceSet:
                let service = SettingsService(store: store(), platform: .mac,
                                              library: PluginLibrary(directory: place.root.appendingPathComponent("plugins")))
                return {
                    if case let .failure(problem) = service.set("redaction.phones", to: .bool(true)) {
                        throw Failed(description: "\(problem)")
                    }
                }
            case .configChange:
                return { try Config.change(at: url) { $0.menuBarIcon = false } }
            case .englishWordsWrite:
                return { try EnglishWords.write([.learn("Quokkaword")], at: url) }
            case .aiConfigApplying:
                return { _ = try AIConfig.applying([.flag(.useSelection, true)], at: url) }
            case .aiConfigApplyingApp:
                return { _ = try AIConfig.applying([.app("com.example.alpha", .noAI(false))], at: url) }
            case .aiConfigUndo:
                // Applied when the Assistant answered; undone later (Undo within its window), after anything between.
                let applied = try AIConfig.applying([.flag(.checkForUpdates, false)], at: url)
                place.undoSawApply = (try? Config.load(from: url))?.checkForUpdates == false
                return { place.undone = try AIConfig.undoing(applied, at: url)?.undone ?? -1 }
            case .iCloudWriteConfig:
                return {
                    let old = try Config.load(from: url)
                    var config = old
                    config.maxTokens = 3333
                    _ = try ICloudSync.writeConfig(config, readAs: old, keys: ["maxTokens"], at: url)
                }
            case .iCloudSyncRun:
                return { try Self.syncRun(place) }
            case .extensionQuarantine:
                return { _ = try ExtensionSources.quarantineConfigFile(at: url, statuses: [:], root: place.root) }
            case .extensionEnable:
                return {
                    try ExtensionSources.enableInConfigFile(ExtensionSource(url: "https://example.com/quality079.git"), at: url,
                                                            quarantining: [:], root: place.root)
                }
            case .writeRenames:
                return { _ = try Config.writeRenames([(old: "beta", new: "beta2")], at: url) }
            case .migrateGeminiCLISession:
                return { _ = try Config.migrateGeminiCLISession(at: url) { true } }
            case .removeRepeatedLanguages:
                return { try Doctor.removeRepeatedLanguages(at: url) }
            case .rewriteStyleMigration:
                return { _ = try Config.writeRewriteStyleMigration(at: url, language: "en") }
            case .writeIfMissing:
                return { _ = try Config.default.writeIfMissing(to: url) }
            }
        }

        func run(_ place: Place) throws { try start(place)() }

        /// A whole sync run that brings a value in: Mac A (the rich file) and Mac B join; B changes `maxTokens`; A's run
        /// takes it. Run again: A syncs once more, nothing new coming in.
        static func syncRun(_ place: Place) throws {
            guard let a = place.macA, let b = place.macB else { throw Failed(description: "setup: no iCloud world") }
            guard place.minute == 0 else {
                place.minute += 1
                a.sync(at: pt(place.minute))
                return
            }
            a.sync(at: pt(1)); b.sync(at: pt(2)); a.sync(at: pt(3))
            b.edit(at: pt(4)) { $0.maxTokens = 3333 }
            b.sync(at: pt(5)); a.sync(at: pt(6))
            place.minute = 6
        }

        /// Whether the writer's own change is in the file (`file` parsed): a row can't pass by not writing.
        func applied(_ file: Any, _ place: Place) -> Bool {
            func at(_ path: String...) -> Any? { Quality079SettingsWritersRig.value(at: path, in: file) }
            switch self {
            case .settingsSave: return at("typeOut") as? Bool == true
            case .settingsAppProfile: return at("appProfiles", "com.example.alpha", "typeOut") as? Bool == true
            case .settingsProvider: return at("openai", "model") as? String == "m-2"
            case .settingsPreset: return at("presetCommands", "translate", "prompt") as? String == "Translate it, kindly."
            case .settingsCommand: return at("customCommands", "[1]", "prompt") as? String == "do beta better"
            case .settingsHiddenWords: return at("redaction", "customWords") as? [String] == ["Alex Chen", "Sam Lee"]
            case .settingsQuitSave: return at("typeOutMistakes") as? Bool == true
            case .settingsServiceSet: return at("redaction", "phones") as? Bool == true
            case .configChange: return at("menuBarIcon") as? Bool == false
            case .englishWordsWrite: return (at("englishWords") as? [String])?.contains("Quokkaword") == true
            case .aiConfigApplying: return at("useSelection") as? Bool == true
            case .aiConfigApplyingApp: return at("appProfiles", "com.example.alpha", "noAI") as? Bool != true
            case .aiConfigUndo: return place.undoSawApply && place.undone == 1 && at("checkForUpdates") as? Bool == true
            case .iCloudWriteConfig, .iCloudSyncRun: return (at("maxTokens") as? NSNumber)?.intValue == 3333
            case .extensionQuarantine:
                return at("extensionFolders") as? [String] == ["/Users/alex/extensions/mine"]
            case .extensionEnable:
                return (at("extensionSources") as? [[String: Any]])?.contains { $0["url"] as? String == "https://example.com/quality079.git" } == true
            case .writeRenames: return at("customCommands", "[1]", "name") as? String == "beta2"
            case .migrateGeminiCLISession: return at("questionBackend") as? String == QuestionBackend.antigravitySession.rawValue
            case .removeRepeatedLanguages:
                return at("outputLanguages") as? [String] == ["en", "zh"] && at("inputLanguages") as? [String] == ["zh", "en", "tlh"]
            case .rewriteStyleMigration:
                return at("rewriteStyles") == nil && (at("presetCommands", "improve", "prompt") as? String)?.isEmpty == false
            case .writeIfMissing: return (try? Data(contentsOf: place.url)) == place.original
            }
        }
    }

    // MARK: - Reading JSON exactly

    /// The value at `path` (an array's element as "[i]"), or nil.
    static func value(at path: [String], in json: Any) -> Any? {
        var here: Any = json
        for key in path {
            if key.hasPrefix("["), key.hasSuffix("]"), let index = Int(key.dropFirst().dropLast()), let array = here as? [Any] {
                guard array.indices.contains(index) else { return nil }
                here = array[index]
            } else if let object = here as? [String: Any], let next = object[key] {
                here = next
            } else {
                return nil
            }
        }
        return here
    }

    /// Every leaf of `json` (a scalar, or an empty object or array) by its path, as an exact text: a number as its
    /// digits (9007199254740993 is not 9007199254740992; 2.0 and 2 are the same value), `true` apart from 1.
    static func leaves(_ json: Any, _ path: [String] = []) -> [[String]: String] {
        switch json {
        case let object as [String: Any] where !object.isEmpty:
            return object.reduce(into: [:]) { out, member in out.merge(leaves(member.value, path + [member.key])) { $1 } }
        case let array as [Any] where !array.isEmpty:
            return array.indices.reduce(into: [:]) { out, i in out.merge(leaves(array[i], path + ["[\(i)]"])) { $1 } }
        default:
            return [path: exact(json)]
        }
    }

    static func exact(_ json: Any) -> String {
        switch json {
        case is NSNull: return "null"
        case let number as NSNumber:
            if number.isBoolean { return "bool \(number.boolValue)" }
            // A whole number read as a float ("2.0": Linux's Foundation spells it so) is the same value as 2.
            let text = number.stringValue, value = number.doubleValue
            if text.contains(where: { ".eE".contains($0) }), value == value.rounded(), abs(value) < 9e15 { return "number \(Int64(value))" }
            return "number " + text
        case let text as String: return "string " + text
        case is [Any]: return "[]"
        case is [String: Any]: return "{}"
        default: return "\(type(of: json))"
        }
    }

    static func shown(_ path: [String]) -> String {
        path.map { $0.isEmpty ? "\"\"" : $0 }.joined(separator: ".")
    }

    /// The leaves of `before` not owned by `writers` that `after` lost or changed: "path: before → after".
    static func lost(_ before: Any, _ after: Any, ownedBy writers: [Writer]) -> [String] {
        let now = leaves(after)
        return leaves(before).filter { path, _ in !writers.contains { $0.owns(path) } }
            .filter { now[$0.key] != $0.value }
            .map { "\(shown($0.key)): \($0.value) → \(now[$0.key] ?? "<gone>")" }.sorted()
    }
}

/// The rig's own checks: the rich file is what the rows assume.
struct Quality079SettingsWritersRigAcceptanceTests {
    typealias Rig = Quality079SettingsWritersRig

    @Test func theRichFileReadsAsTheProductReadsIt() throws {
        let place = try Rig.Place("rig", sync: false)
        let config = try Config.load(from: place.url)
        // Values the product reads as something else than the file says: a writer that doesn't own them must not write
        // what it read.
        #expect(config.maxTokens == 2000)
        #expect(config.timeoutSeconds == 86_400)
        #expect(config.voiceLimitMinutes == 60)
        #expect(config.autocomplete == false)
        #expect(config.chineseCharacters == nil)
        // A code this version doesn't know and a repeated one are left out on read.
        #expect(config.inputLanguages == [.chinese, .english])
        #expect(config.customCommands.map(\.name) == ["alpha", "beta"])
        #expect(config.unreadCustomCommands.count == 1)
        let leaves = Rig.leaves(try place.file())
        #expect(leaves[["futureBig"]] == "number 9007199254740993")
        #expect(leaves[["futureTrue"]] == "bool true")
        #expect(leaves[["appProfiles", "com.example.beta", "futureWhole"]] == "number 1")
    }
}
