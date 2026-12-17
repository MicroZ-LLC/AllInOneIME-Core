import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Plan row 14 (G9), the manifests anyone can write: a script extension bundle's `extension.json` (with the
// `@allinoneime.` / `@raycast.` lines of a script's header, the other half of the same protocol) and a plugin's
// `plugin.json` (with its `install.json`). Whatever their bytes, loading them never traps: a bundle loads with its
// commands, snippets and problems or is refused (`ExtensionStore.loadBundle`), each command takes any text as its
// arguments and says what its completion source does; a plugin's manifest decodes or not, says its problem, its hosts,
// its sources' summaries, and a decoded one encodes to what reads back the same; the plugin folder loads
// (`PluginStore.load`, every 16th case: it reads a folder).
//
// Each run is in a child process (an exit test): a trap fails the test with the case and its input (FuzzKit.swift).

struct ManifestFuzzTests {
    static let regularCases = 2000

    static func file(_ path: String) -> Data? {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        return try? Data(contentsOf: root.appendingPathComponent(path))
    }

    // MARK: - extension.json

    static let bundleSample = #"""
    {"schemaVersion": 1, "name": "tools", "title": "Tools", "version": 2, "author": "Alex Chen", "description": "Things",
     "preferences": [{"name": "unit", "type": "dropdown", "title": "Unit", "required": true, "default": "c",
                      "data": [{"title": "Celsius", "value": "c"}, {"title": "Fahrenheit", "value": "f"}]},
                     {"name": "on", "type": "checkbox", "default": true}],
     "commands": [{"script": "run.sh", "name": "conv", "alias": "cv", "title": "Convert", "output": "list", "input": "optional",
                   "argument1": {"type": "dropdown", "placeholder": "unit", "data": [{"title": "C", "value": "c"}]},
                   "argument2": {"type": "text", "placeholder": "n", "percentEncoded": true}, "background": false,
                   "confirm": "true", "timeout": 30, "queryDelay": 250, "status": "self", "statusRefresh": "5m",
                   "icon": "🌡", "currentDirectoryPath": ".", "keywords": "a, b", "group": "G",
                   "completion": {"prefix": "PROJ-", "list": true, "query": true, "queryMinChars": 2, "refresh": "7d",
                                  "minChars": 1, "compare": "prefix", "insert": {"default": ["{arg}", "{match}"], "chat": null}}}],
     "snippets": [{"name": "sig", "alias": "sg", "text": "Best,\n{cursor}", "summary": "Signature", "icon": "pencil", "color": "#336699"}]}
    """#

    static func bundleMutator() -> FuzzMutator {
        var samples = [Data(bundleSample.utf8)]
        for path in ["Examples/extensions/units/extension.json", "Examples/extensions/bookmarks/extension.json"] {
            if let data = file(path) { samples.append(data) }
        }
        let keys = ["schemaVersion", "name", "title", "version", "author", "description", "preferences", "commands", "snippets",
                    "script", "alias", "output", "input", "argument1", "argument2", "argument3", "background", "confirm",
                    "timeout", "queryDelay", "status", "statusRefresh", "icon", "currentDirectoryPath", "keywords", "group",
                    "completion", "prefix", "list", "query", "queryMinChars", "refresh", "minChars", "compare", "insert",
                    "default", "chat", "terminal", "type", "placeholder", "optional", "percentEncoded", "secure", "data",
                    "value", "required", "text", "summary", "color"]
        return FuzzMutator(samples: samples, knownKeys: keys)
    }

    /// A script file as the cache holds it: runnable, its header's keys.
    static func scriptFile(_ metadata: (front: ScriptCommand.FrontEnd, keys: [String: String])?) -> ExtensionCache.File {
        ExtensionCache.File(date: Date(timeIntervalSince1970: 0), size: 10, mode: 0o755, metadata: metadata,
                            firstLine: "#!/bin/sh", json: nil, executable: true, binary: false, digest: Data())
    }

    static let folder = URL(fileURLWithPath: "/tmp/allinoneime-fuzz/bundle", isDirectory: true)

    /// Everything that reads `data` as an extension.json, and what is made of each command it loads.
    static func exerciseBundle(_ data: Data, _ g: inout SplitMix64) {
        let words = InterfaceWords(language: "en")
        let result = ExtensionStore.loadBundle(data, folder: folder) { _ in scriptFile(nil) }
        guard case let .success((bundle, commands, snippets, skipped)) = result else { return }
        _ = (bundle.values([:]), bundle.missing([:]), snippets.map(\.definition), skipped.count)
        for command in commands {
            _ = command.arguments(from: FuzzValues.string(&g))
            if case let .success(source)? = command.completion { _ = source.scriptSummary(in: words) }
        }
    }

    @Test func extensionJSONNeverTraps() async {
        let result = await #expect(processExitsWith: .success, observing: [\.standardErrorContent], "extension.json fuzz") {
            Self.bundleChild()
        }
        let mutator = Self.bundleMutator()
        Fuzz.report(result, name: "extension", seed: Fuzz.seed, count: Fuzz.cases(Self.regularCases), run: getpid()) {
            Fuzz.shown(mutator.document(&$0))
        }
    }

    static func bundleChild() {
        let mutator = Self.bundleMutator()
        Fuzz.run("extension", seed: Fuzz.seed, count: Fuzz.cases(Self.regularCases), run: getppid()) { g, _, _ in
            let data = mutator.document(&g)
            Self.exerciseBundle(data, &g)
        }
    }

    // MARK: - A script's header

    static let headerKeys = ["schemaVersion", "title", "name", "alias", "mode", "output", "input", "argument1", "argument2",
                             "argument3", "background", "confirm", "timeout", "queryDelay", "status", "statusRefresh",
                             "refreshTime", "icon", "currentDirectoryPath", "packageName", "needsConfirmation", "platform",
                             "completion", "keywords", "description", "group"]

    /// A script's text: a shebang, `@allinoneime.` or `@raycast.` lines with any keys and values, comment marks of any
    /// kind, and text around them.
    static func header(_ g: inout SplitMix64) -> String {
        var lines = [g.pick(["#!/bin/sh", "#!/usr/bin/env python3", "", "\u{FEFF}#!/bin/bash", "#!"])]
        let front = g.oneIn(3) ? "raycast" : "allinoneime"
        for _ in 0..<g.below(12) {
            let mark = g.pick(["#", "//", "--", ";", "%", "'", "*", "# #", "", "x #"])
            let key = g.oneIn(8) ? FuzzValues.string(&g, pieces: 2) : g.pick(headerKeys)
            let value: String
            switch g.below(5) {
            case 0: value = g.pick(FuzzValues.numberLiterals) + g.pick(["", "s", "m", "h", "d", "ms"])
            case 1: value = g.oneIn(2) ? "1" : g.pick(["fullOutput", "inline", "compact", "silent", "list", "show", "self", "true"])
            case 2: value = #"{"type": "dropdown", "placeholder": "u", "data": [{"title": 1, "value": null}]}"#
            default: value = FuzzValues.string(&g)
            }
            lines.append("\(mark) @\(front).\(key) \(value)")
        }
        return lines.joined(separator: g.pick(["\n", "\r\n", "\r"]))
    }

    @Test func aScriptsHeaderNeverTraps() async {
        let result = await #expect(processExitsWith: .success, observing: [\.standardErrorContent], "script header fuzz") {
            Self.headerChild()
        }
        Fuzz.report(result, name: "header", seed: Fuzz.seed, count: Fuzz.cases(Self.regularCases), run: getpid()) {
            Self.header(&$0).debugDescription
        }
    }

    static func headerChild() {
        let file = folder.appendingPathComponent("run.sh")
        Fuzz.run("header", seed: Fuzz.seed, count: Fuzz.cases(Self.regularCases), run: getppid()) { g, _, _ in
            let text = Self.header(&g)
            if case let .success(command)? = ScriptCommand.read(text, file: file, executable: true) {
                _ = command.arguments(from: FuzzValues.string(&g))
            }
        }
    }

    // MARK: - plugin.json

    static func pluginMutator() -> FuzzMutator {
        var samples: [Data] = []
        for path in ["Plugins/github/plugin.json", "Plugins/xe/plugin.json", "Plugins/x/plugin.json",
                     "Tests/AllInOneIMECoreTests/Fixtures/Suggestions/plugins/github/plugin.json",
                     "Tests/AllInOneIMECoreTests/Fixtures/Suggestions/plugins/aws/plugin.json",
                     "Tests/AllInOneIMECoreTests/Fixtures/plugins/stock/plugin.json"] {
            if let data = file(path) { samples.append(data) }
        }
        samples.append(Data(#"{"name": "look", "version": "1.0", "type": "link", "url": "https://example.com/?q={input}"}"#.utf8))
        samples.append(Data(#"{"name": "tone", "version": "1.0", "type": "prompt", "prompt": "Be kind.", "ascii": true}"#.utf8))
        let keys = ["name", "version", "api", "minAppVersion", "type", "summary", "script", "prompt", "hosts", "timeoutSeconds",
                    "ascii", "author", "homepage", "icon", "color", "url", "completions", "preferences", "en", "zh", "title",
                    "prefix", "minChars", "compare", "list", "refresh", "query", "queryMinChars", "insert", "default", "chat",
                    "terminal", "placeholder", "files", "source"]
        return FuzzMutator(samples: samples, knownKeys: keys)
    }

    /// Everything that reads `data` as a plugin.json.
    static func exercisePlugin(_ data: Data, index: Int, folder: URL, findings: Fuzz.Findings) {
        let words = InterfaceWords(language: "en")
        if let manifest = try? JSONDecoder().decode(PluginManifest.self, from: data) {
            _ = (manifest.problem(appVersion: "0.7.9"), manifest.problem(appVersion: ""), manifest.destinationHosts,
                 manifest.timeout, manifest.typesLatin, manifest.summary?.text(chinese: true))
            for source in manifest.completions { _ = source.summary(hosts: manifest.hosts, in: words) }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            if let encoded = try? encoder.encode(manifest) {
                let again = try? JSONDecoder().decode(PluginManifest.self, from: encoded)
                if again.flatMap({ try? encoder.encode($0) }) != encoded {
                    findings.note("case \(index): the plugin manifest's encoding doesn't read back the same")
                }
            }
        }
        _ = try? JSONDecoder().decode(PluginInstallRecord.self, from: data)
        guard index % 16 == 0 else { return }
        let plugin = folder.appendingPathComponent("fuzz", isDirectory: true)
        try? FileManager.default.createDirectory(at: plugin, withIntermediateDirectories: true)
        try? data.write(to: plugin.appendingPathComponent("plugin.json"))
        try? data.write(to: plugin.appendingPathComponent("install.json"))
        _ = PluginStore.load(from: folder, appVersion: "0.7.9")
    }

    @Test func pluginJSONNeverTraps() async {
        let result = await #expect(processExitsWith: .success, observing: [\.standardErrorContent], "plugin.json fuzz") {
            try Self.pluginChild()
        }
        let mutator = Self.pluginMutator()
        Fuzz.report(result, name: "plugin", seed: Fuzz.seed, count: Fuzz.cases(Self.regularCases), run: getpid()) {
            Fuzz.shown(mutator.document(&$0))
        }
    }

    static func pluginChild() throws {
        let folder = TestScratch.temporary("fuzz-plugins-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let mutator = Self.pluginMutator()
        Fuzz.run("plugin", seed: Fuzz.seed, count: Fuzz.cases(Self.regularCases), run: getppid()) { g, index, findings in
            Self.exercisePlugin(mutator.document(&g), index: index, folder: folder, findings: findings)
        }
    }

    /// The samples are what they say: valid manifests (a mutation starts from a document that loads).
    @Test func theSamplesLoad() throws {
        let bundle = ExtensionStore.loadBundle(Data(Self.bundleSample.utf8), folder: Self.folder) { _ in Self.scriptFile(nil) }
        guard case let .success((_, commands, snippets, skipped)) = bundle else {
            Issue.record("the bundle sample doesn't load: \(bundle)")
            return
        }
        #expect(commands.map(\.name) == ["conv"] && snippets.map(\.name) == ["sig"], "\(skipped)")
        #expect(Self.pluginMutator().samples.count >= 6)
    }
}
