import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Plan row 14 (G9), config.json: a file the user, an editor, iCloud sync or another version of the app writes. Whatever
// its bytes, reading it never traps: `Config.load` decodes it or throws, Settings' first look at it
// (`ConfigFile.uiLanguage`) and Doctor's checks of it (`Doctor.configFindings`) read it, Settings builds its document
// from it (`SettingsService.document`, every 16th case: it is the slowest), and a change written into it in place
// (`Config.change`, `JSONFileText.patched`) neither traps nor drops a key this version doesn't know. A config it decodes
// decodes again, the same, from what it encodes.
//
// Each run is in a child process (an exit test): a trap fails this test with the case it was in and its input, not the
// run. Regular runs: `regularCases` cases; FUZZ_CASES=100000 for the plan's number (see FuzzKit.swift).

struct ConfigFuzzTests {
    static let regularCases = 1500

    /// A config with most of its parts filled in, as a file of a user who has set things holds it.
    static let richSample = #"""
    {"provider": "anthropic", "anthropic": {"model": "claude-test", "effort": "high", "baseURL": "https://api.example.com"},
     "openai": {"model": "gpt-test"}, "gemini": {"model": "gemini-test"},
     "awsProfile": "default", "region": "us-west-2", "modelId": "model.test", "maxTokens": 4000, "temperature": 0.7,
     "timeoutSeconds": 30, "rewriteStyles": ["口语", "Formal"], "outputLanguages": ["en", "zh"],
     "inputLanguages": ["english", "chinese"], "uiLanguage": "en", "commandTrigger": "@", "actionKey": "rightOption",
     "customCommands": [{"name": "weekly", "type": "prompt", "prompt": "Sum up.", "summary": "Weekly", "icon": "star", "color": "#FF8800"},
                        {"name": "now", "type": "run", "argv": ["/usr/bin/true"]}],
     "presetCommands": {"improve": {"name": "fix"}, "translate": {"deleted": true}},
     "extensionFolders": ["~/Scripts"], "disabledExtensions": ["a/b"], "hiddenFromCommandList": ["x"],
     "extensionPreferences": {"bundle": {"token": "t"}},
     "typeOut": true, "typeOutRate": 16, "typeOutVaries": true, "typeOutMistakes": false,
     "fuzzyPinyin": ["zh=z"], "chineseCharacters": "traditional", "pinyinScheme": "xiaohe", "candidateLayout": "vertical",
     "textReplacements": true, "switchKey": "capsLock",
     "englishWords": ["GitHub"], "addedEnglishWords": ["Kubernetes"], "removedCandidates": ["你好"],
     "appProfiles": {"com.apple.mail": {"rewriteStyles": ["正式"], "noAI": true, "insert": "paste"}, "com.example.a": {}},
     "redaction": {"enabled": true, "emails": false, "customWords": ["Blue", "Green"]},
     "autocomplete": true, "iCloudSync": {"enabled": false, "settings": false, "hiddenWords": true},
     "notes": {"destination": "markdown", "folder": "~/Notes"},
     "suggestions": true, "completionSourcesOff": ["github/issues"], "pluginsSeen": ["github"],
     "pluginPreferences": {"github": {"repos": "octo-org/octo-repo"}}, "clipboardHistory": true, "clipboardHistoryLimit": 200,
     "extensionSources": [{"url": "https://github.com/someone/extensions.git"}],
     "rememberQuestions": true, "questionRounds": 3, "voiceInput": true, "futureKey": [1, 2]}
    """#

    static func mutator() -> FuzzMutator {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        var samples = [Data(richSample.utf8), Data("{}".utf8)]
        if let encoded = try? encoder.encode(Config.default) { samples.append(encoded) }
        if let rich = try? JSONDecoder().decode(Config.self, from: Data(richSample.utf8)), let encoded = try? encoder.encode(rich) {
            samples.append(encoded)
        }
        return FuzzMutator(samples: samples, knownKeys: Config.allKeys + Config.retiredKeys)
    }

    /// The top-level members of `data` this version doesn't know, as JSON text (nil: not an object, or a key twice).
    static func unknownMembers(_ data: Data) -> [String: String]? {
        guard let keys = FuzzJSON.parse(data)?.keys, Set(keys).count == keys.count,
              let parsed = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        let known = Set(Config.allKeys + Config.retiredKeys)
        var out: [String: String] = [:]
        for key in parsed.keys where !known.contains(key) { out[key] = FuzzJSON.from(parsed[key]!).text }
        return out
    }

    /// One case: everything that reads `data` as config.json, in `folder`.
    static func exercise(_ data: Data, folder: URL, index: Int, findings: Fuzz.Findings) {
        let url = folder.appendingPathComponent("config.json")
        try? data.write(to: url)
        _ = ConfigFile.uiLanguage(from: url)
        var loaded: Config?, problem: String?
        do {
            loaded = try Config.load(from: url)
        } catch {
            problem = String(describing: error)
        }
        _ = Doctor.configFindings(data: data, error: problem, config: loaded, language: "en")
        guard let config = loaded else { return }
        // Encoding is a fixed point: what is written reads back as what writes the same (an empty app profile is read
        // and not written, so the configs themselves may differ by one).
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        if let encoded = try? encoder.encode(config) {
            if let again = try? JSONDecoder().decode(Config.self, from: encoded) {
                if (try? encoder.encode(again)) != encoded { findings.note("case \(index): the config's encoding doesn't read back the same") }
            } else {
                findings.note("case \(index): the config's own encoding doesn't decode")
            }
        }
        // (A typing speed past Int's range, 0 or near it traps Settings' label of it today: FuzzRegressionTests.)
        if index % 16 == 0, Fuzz.includeKnown || (1e-6...1e6).contains(config.typeOutRate) {
            let library = PluginLibrary(directory: folder.appendingPathComponent("plugins", isDirectory: true))
            _ = SettingsService(store: SettingsStore(configURL: url), platform: .mac, library: library).document()
        }
        // A change written in place keeps the keys this version doesn't know.
        // (Not a file that starts with a BOM: written whole, its numbers rewritten; FuzzRegressionTests has it.)
        let unknown = data.starts(with: [0xEF, 0xBB, 0xBF]) ? nil : unknownMembers(data)
        guard (try? Config.change(at: url, { $0.typeOut.toggle() })) != nil else { return }
        guard let unknown, let after = try? Data(contentsOf: url) else { return }
        guard let kept = (try? JSONSerialization.jsonObject(with: after)) as? [String: Any] else {
            findings.note("case \(index): after a change the file isn't a JSON object: \(Fuzz.shown(after).prefix(300))")
            return
        }
        for (key, text) in unknown.sorted(by: { $0.key < $1.key }) where kept[key].map({ FuzzJSON.from($0).text }) != text {
            findings.note("case \(index): a change dropped or altered the unknown key \(key.debugDescription) (\(text.prefix(80)))")
        }
    }

    @Test func theRichSampleIsAValidConfig() throws {
        let config = try JSONDecoder().decode(Config.self, from: Data(Self.richSample.utf8))
        #expect(config.typeOut && config.maxTokens == 4000)
    }

    @Test func configJSONNeverTraps() async {
        let result = await #expect(processExitsWith: .success, observing: [\.standardErrorContent], "config.json fuzz") {
            try Self.configChild()
        }
        let mutator = Self.mutator()
        Fuzz.report(result, name: "config", seed: Fuzz.seed, count: Fuzz.cases(Self.regularCases), run: getpid()) {
            Fuzz.shown(mutator.document(&$0))
        }
    }

    static func configChild() throws {
        let folder = TestScratch.temporary("fuzz-config-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let mutator = Self.mutator()
        Fuzz.run("config", seed: Fuzz.seed, count: Fuzz.cases(Self.regularCases), run: getppid()) { g, index, findings in
            Self.exercise(mutator.document(&g), folder: folder, index: index, findings: findings)
        }
    }

    /// The in-place writer on its own, faster than through the file: any text, any keys set or removed. Never a trap. A
    /// text that is a JSON object (as the config's readers read it, `supported`) is always patched, and what it returns
    /// reads back as that object with each key asked for set to its value or gone, and every other key as it was. Any
    /// other text it returns is a JSON object.
    @Test func thePatcherNeverTraps() async {
        let result = await #expect(processExitsWith: .success, observing: [\.standardErrorContent], "JSONFileText.patched fuzz") {
            Self.patcherChild()
        }
        let mutator = Self.mutator()
        Fuzz.report(result, name: "patcher", seed: Fuzz.seed, count: Fuzz.cases(Self.regularCases * 4), run: getpid()) {
            let (text, object, keys) = Self.patchInput(mutator, &$0)
            return "text \(text.debugDescription) setting \(object.mapValues { "\($0)" }) keys \(keys.sorted())"
        }
    }

    static func patcherChild() {
        let mutator = Self.mutator()
        Fuzz.run("patcher", seed: Fuzz.seed, count: Fuzz.cases(Self.regularCases * 4), run: getppid()) { g, index, findings in
            let (text, object, keys) = Self.patchInput(mutator, &g)
            let out = JSONFileText.patched(text, setting: object, keys: keys)
            guard var expected = Self.supported(Data(text.utf8)) else {
                if let out, !((try? JSONSerialization.jsonObject(with: Data(out.utf8))) is [String: Any]) {
                    findings.note("case \(index): patched text isn't a JSON object")
                }
                return
            }
            for key in keys { expected[key] = object[key] }
            // Nested too deep to be read back (none the generator makes): refused, as any reader refuses it.
            guard Self.depth(.object(expected)) <= OutsideJSON.maximumDepth else { return }
            guard let out else {
                findings.note("case \(index): a valid JSON object wasn't patched (keys \(keys.sorted()))")
                return
            }
            guard let after = Self.supported(Data(out.utf8)) else {
                findings.note("case \(index): patched text isn't a JSON object: \(out.prefix(300).debugDescription)")
                return
            }
            for key in Set(expected.keys).union(after.keys).sorted() where after[key] != expected[key] {
                let what = keys.contains(key) ? "not set as asked" : "changed though not asked"
                findings.note("case \(index): key \(key.debugDescription) \(what): \(after[key].map(\.json) ?? "gone"), "
                              + "not \(expected[key].map(\.json) ?? "gone")")
            }
        }
    }

    /// `data`'s members when it is a JSON object as the config's readers read it (`OutsideJSON`'s check and
    /// `JSONSerialization`, which the patch and `AIConfig.patchingFile` use, and `JSONDecoder`, which `Config.load` uses);
    /// nil for anything else. Read with `JSONDecoder`, as the values to set were (`patchInput`), so that a number
    /// compares as the same `Double`.
    static func supported(_ data: Data) -> [String: AIConfig.JSONValue]? {
        guard (try? OutsideJSON.object(with: data)) is [String: Any] else { return nil }
        return try? JSONDecoder().decode([String: AIConfig.JSONValue].self, from: data)
    }

    /// How deep `value` nests objects and arrays (a scalar: 0).
    static func depth(_ value: AIConfig.JSONValue) -> Int {
        switch value {
        case let .array(items): return 1 + (items.map(depth).max() ?? 0)
        case let .object(fields): return 1 + (fields.values.map(depth).max() ?? 0)
        default: return 0
        }
    }

    static func patchInput(_ mutator: FuzzMutator, _ g: inout SplitMix64)
        -> (text: String, object: [String: AIConfig.JSONValue], keys: Set<String>) {
        let text = String(decoding: mutator.document(&g), as: UTF8.self)
        var keys: [String] = []
        var object: [String: AIConfig.JSONValue] = [:]
        for _ in 0..<(1 + g.below(4)) {
            let key = g.pick(mutator.knownKeys + ["unknownKey"])
            keys.append(key)
            if !g.oneIn(3), let value = try? JSONDecoder().decode(AIConfig.JSONValue.self, from: mutator.value(&g).data) {
                object[key] = value
            }
        }
        return (text, object, Set(keys))
    }
}
