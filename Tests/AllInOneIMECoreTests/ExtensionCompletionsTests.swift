import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, SuggestionsOneAtATime())
struct ExtensionCompletionsTests {
    func inEnglish(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en", body) }

    final class Extensions: @unchecked Sendable {
        let folder: URL

        init() throws {
            folder = TestScratch.temporary("extension-completions-\(UUID().uuidString)",
                                                                                 isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }

        deinit { try? FileManager.default.removeItem(at: folder) }

        @discardableResult
        func script(_ path: String, metadata: [String], body: String) throws -> URL {
            let url = folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let text = (["#!/bin/sh"] + metadata.map { "# @allinoneime." + $0 } + [body]).joined(separator: "\n") + "\n"
            try Data(text.utf8).write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            return url
        }

        func write(_ path: String, _ text: String) throws {
            let url = folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }

        func read(_ path: String) -> String? { try? String(contentsOf: folder.appendingPathComponent(path), encoding: .utf8) }

        var index: ExtensionIndex { ExtensionStore.load([ExtensionStore.Folder(path: folder.path, found: false)]) }

        func command(_ name: String) -> ScriptCommand? { index.commands.first { $0.name == name } }
    }

    static let ticketsBody = #"""
        dir="$(cd "$(dirname "$0")" && pwd)"
        printf '%s|%s|%s\n' "$ALLINONEIME_COMPLETION" "$#" "$*" >> "$dir/calls.log"
        env | grep '^ALLINONEIME_' | sort > "$dir/env-$ALLINONEIME_COMPLETION.txt"
        if [ "$ALLINONEIME_COMPLETION" = query ]; then
          printf '{"items": [{"match": "TCK-%s9", "title": "Found", "variables": {"title": "Found %s", "url": "https://tickets.example.com/TCK-%s9"}}]}' "$1" "$1" "$1"
        else
          cat "$dir/list.json"
        fi
        """#

    static let listJSON = #"""
        {"items": [
          {"match": "TCK-12", "title": "Fix login", "variables": {"title": "Fix login", "url": "https://tickets.example.com/TCK-12"}},
          {"match": "TCK-17", "title": "Dark mode", "variables": {"title": "Dark mode"}},
          {"match": "TCK 99", "title": "A space in the match"}
        ]}
        """#

    static func declaration(_ fields: String = "") -> String {
        #"completion {"prefix": "TCK-", "list": true, "refresh": "1h", "insert": {"default": ["[{title}]({url})", "{arg}"]}"#
            + fields + "}"
    }

    static func tickets(in extensions: Extensions, declaration: String = declaration()) throws -> ScriptCommand {
        try extensions.script("tickets.sh", metadata: ["schemaVersion 1", "title Tickets", declaration], body: ticketsBody)
        try extensions.write("list.json", listJSON)
        return try #require(extensions.command("tickets"))
    }

    static func world(_ extensions: Extensions, on: [ScriptCommand]) -> (SuggestionsWorld, (inout SessionServices) -> Void) {
        world({ extensions.index }, on: on)
    }

    static func world(_ index: @escaping @Sendable () -> ExtensionIndex, on: [ScriptCommand])
        -> (SuggestionsWorld, (inout SessionServices) -> Void) {
        let world = SuggestionsWorld()
        for command in on {
            guard case let .success(source)? = command.completion else { continue }
            world.config.setCompletionSource(source, of: command, enabled: true)
        }
        world.switches = world.config.suggestionsSettings()
        let adjust: (inout SessionServices) -> Void = { services in
            services.loadExtensions = { _, _ in index() }
            services.extensionPreferences = { bundle, _ in bundle.values(["token": "s3cret"]) }
        }
        return (world, adjust)
    }

    @Test func aScriptsLineDeclaresItsSource() throws {
        let extensions = try Extensions()
        let command = try Self.tickets(in: extensions, declaration: Self.declaration(#", "query": true, "queryMinChars": 2"#))
        guard case let .success(source)? = command.completion else { Issue.record("\(String(describing: command.completion))"); return }
        #expect(source.name == "tickets" && source.title.en == "Tickets")
        #expect(source.prefix == "TCK-" && source.minChars == 1 && source.compare == .prefix && source.list && source.refresh == 3600)
        #expect(source.query && source.queryMinChars == 2)
        #expect(source.insert.default == .templates(["[{title}]({url})", "{arg}"]))
        #expect(command.input == .required && command.output == .insert, "still a command as before")
    }

    @Test func aBundleEntryIsUsedOverTheLine() throws {
        let extensions = try Extensions()
        try extensions.script("team/issues.sh", metadata: ["schemaVersion 1", ##"completion {"prefix": "#", "list": true}"##],
                              body: "echo")
        try extensions.write("team/extension.json", #"""
            { "schemaVersion": 1, "name": "team", "title": "Team",
              "commands": [{ "script": "issues.sh", "title": "Team issues",
                             "completion": { "name": "other", "title": "Other", "prefix": "ISS-", "list": true, "query": true } }] }
            """#)
        let command = try #require(extensions.command("issues"))
        guard case let .success(source)? = command.completion else { Issue.record("\(String(describing: command.completion))"); return }
        #expect(source.prefix == "ISS-" && source.query, "the entry's")
        #expect(source.name == "issues" && source.title.en == "Team issues", "the command's")
        #expect(command.completionTurn == "bundle:team" && CompletionSourceKey(extension: command).source == "team/issues")
    }

    @Test(TaskLanguage("en"), arguments: [
        (#"{"query": true, "list": false}"#, "a completion without a prefix can't query"),
        (#"{"compare": "prefix", "list": true}"#, "a completion without a prefix must compare exact"),
        (##"{"prefix": "#", "list": true, "insert": {"default": "{arg"}}"##, "insert.default isn't a template"),
        (#"{"prefix": "@x", "list": true}"#, "the prefix must be"),
        ("[1, 2]", "completion must be a JSON object"),
        ("{not json", "completion must be a JSON object"),
    ])
    func aBadDeclarationIsRefusedAndTheCommandLoads(_ json: String, _ reason: String) throws {
        let extensions = try Extensions()
        let command = try Self.tickets(in: extensions, declaration: "completion " + json)
        guard case let .failure(refused)? = command.completion else { Issue.record("not refused: \(json)"); return }
        #expect(refused.reason.hasPrefix(reason) && refused.name == "tickets", "\(refused.reason)")
        #expect(extensions.index.skipped.isEmpty)
    }

    @Test func noLineNoSource() throws {
        let extensions = try Extensions()
        try extensions.script("plain.sh", metadata: ["schemaVersion 1"], body: "echo")
        #expect(try #require(extensions.command("plain")).completion == nil)
    }

    @Test func aNullIsAsIfNotThere() throws {
        let extensions = try Extensions()
        try extensions.script("crm/contacts.sh", metadata: [], body: Self.ticketsBody)
        try extensions.script("crm/deals.sh", metadata: [], body: Self.ticketsBody)
        try extensions.write("crm/extension.json", #"""
            { "schemaVersion": 1, "name": "crm", "title": null, "version": null, "description": null, "snippets": null,
              "preferences": [{ "name": "region", "type": "textfield", "title": null, "default": null, "data": [{ "value": "eu", "title": null }] }],
              "commands": [{ "script": "contacts.sh", "title": "Contacts", "completion": null, "description": null, "icon": null },
                           { "script": "deals.sh", "title": null, "completion": { "prefix": "TCK-", "list": true, "insert": null } }] }
            """#)
        let index = extensions.index
        #expect(index.skipped.isEmpty, "\(index.skipped)")
        let contacts = try #require(extensions.command("contacts")), deals = try #require(extensions.command("deals"))
        #expect(contacts.title == "Contacts" && contacts.description == nil && contacts.completion == nil,
                "\(String(describing: contacts.completion))")
        guard case let .success(source)? = deals.completion else { Issue.record("\(String(describing: deals.completion))"); return }
        #expect(deals.title == "deals" && source.prefix == "TCK-" && source.title.en == "deals")
        let bundle = try #require(index.bundles.first { $0.name == "crm" })
        #expect(bundle.title == "crm" && bundle.version == nil && bundle.description == nil)
        let region = try #require(bundle.preferences.first)
        #expect(region.title == "region" && region.defaultValue == nil && region.choices.map(\.title) == ["eu"])
    }

    @Test func itsReasonsAndFailuresInTheInterfaceLanguage() async throws {
        let extensions = try Extensions()
        let command = try Self.tickets(in: extensions)
        guard case let .success(source)? = command.completion else { Issue.record("no source"); return }
        let script = InputSession.ActiveSource(origin: .script(command, bundle: nil, scriptSHA256: ""), source: source,
                                               key: CompletionSourceKey(extension: command))
        let world = SuggestionsWorld()
        let plugin = try world.github()
        let pluginSource = try #require(plugin.manifest.completions.first)
        let fromPlugin = InputSession.ActiveSource(origin: .plugin(plugin, hosts: [], scriptSHA256: ""), source: pluginSource,
                                                   key: CompletionSourceKey(plugin: plugin.name, source: pluginSource.name))
        struct Silent: Error, CustomStringConvertible { var description: String { "" } }
        func reason(_ json: String) -> String? {
            if case let .failure(refusal) = CompletionDeclaration.extensionSource(json, name: "tickets", title: "Tickets") { return refusal.reason }
            return nil
        }
        await withInterfaceLanguage("en") {
            #expect(reason("[1]") == "completion must be a JSON object")
            #expect(script.describe(failed: Silent()) == "The program failed" && fromPlugin.describe(failed: Silent()) == "The plugin failed")
            #expect(script.describe(failed: CommandRunner.RunError.timedOut(3)) == "Stopped after 3 seconds")
        }
        await withInterfaceLanguage("zh-Hans") {
            #expect(reason("[1]") == "completion 必须是 JSON 对象")
            #expect(script.describe(failed: Silent()) == "程序出错了" && fromPlugin.describe(failed: Silent()) == "插件出错了")
            #expect(script.describe(failed: CommandRunner.RunError.timedOut(3)) == "运行超过 3 秒，已停止")
            #expect(script.describe(failed: ExtensionCompletionError.scriptChanged) == "扩展在打开补全以后改过，没有运行")
        }
    }

    #if !os(Windows)
    @Test func theBookmarksExampleCompletes() async throws {
        try await inEnglish {
            let index = ExtensionStore.load([.init(path: ExtensionExamplesTests.examples.path, found: false)])
            let bm = try #require(index.commands.first { $0.name == "bm" })
            guard case let .success(source)? = bm.completion else { Issue.record("\(String(describing: bm.completion))"); return }
            #expect(source.prefix == "bm." && source.list && !source.query && source.insert.terminal == .off)
            let (world, adjust) = Self.world({ index }, on: [bm])
            let field = world.field(adjust)
            field.host.document = "See "
            field.type("bm.sw")
            #expect(field.settle(timeout: 15) { field.rows.map(\.text) == ["bm.swift"] }, "\(field.rows.map(\.text))")
            #expect(field.press(SuggestionKeys.tab))
            #expect(field.document == "See [Swift](https://www.swift.org)", "\(field.document)")
        }
    }

    @Test func inCodeTheWordHeldIsTakenOutBeforeTheCheck() async throws {
        try await inEnglish {
            let index = ExtensionStore.load([.init(path: ExtensionExamplesTests.examples.path, found: false)])
            let bm = try #require(index.commands.first { $0.name == "bm" })
            let (world, adjust) = Self.world({ index }, on: [bm])
            world.addCode("python", packs: [try SuggestionsCodingPacksTests.shipped("python")])
            let field = world.codeField(adjust)
            @discardableResult
            func press(_ key: KeyEvent) -> Bool {
                var context = field.host.context
                let caret = (field.host.document as NSString).length + (field.host.preedit as NSString).length
                context.selectedRange = caret..<caret
                let handled = field.host.press(key, with: context)
                if !handled, key.key == .character, let text = key.printableText { field.host.document += text }
                field.noteTimers()
                return handled
            }
            field.host.document = "See "
            for character in "bm.sw" { press(SuggestionKeys.key(character)) }
            #expect(field.host.composer.codeWord == "sw")
            #expect(field.settle(timeout: 15) { field.rows.map(\.text).first == "bm.swift" }, "\(field.rows.map(\.text))")
            let before = field.host.outputs.count
            #expect(press(SuggestionKeys.tab))
            let checks = field.host.outputs.dropFirst(before).compactMap { output -> ReplacementCheck? in
                if case let .checkNextReplace(check) = output { return check } else { return nil }
            }
            #expect(checks == [ReplacementCheck(expected: "bm.", otherwise: "sw")])
            #expect(field.document == "See [Swift](https://www.swift.org)", "\(field.document)")
        }
    }
    #endif

    @Test func onUntilTurnedOff() async throws {
        try await inEnglish {
            let extensions = try Extensions()
            let command = try Self.tickets(in: extensions)
            let (world, adjust) = Self.world(extensions, on: [])
            #expect(world.config.completionSources.isEmpty)
            let on = world.field(adjust)
            on.type("TCK-1")
            #expect(on.settle(timeout: 15) { on.rows.map(\.text) == ["TCK-12", "TCK-17"] }, "\(on.rows.map(\.text))")
            #expect(on.footer.contains("Tickets"), "\(on.footer)")
            #expect(on.press(SuggestionKeys.tab))
            #expect(on.document == "[Fix login](https://tickets.example.com/TCK-12)", "\(on.document)")
            #expect(extensions.read("calls.log") == "load|0|\n", "its list, with no arguments")

            try FileManager.default.removeItem(at: extensions.folder.appendingPathComponent("calls.log"))
            guard case let .success(source)? = command.completion else { Issue.record("no source"); return }
            let (off, adjustOff) = Self.world(extensions, on: [])
            off.config.setCompletionSource(source, of: command, enabled: false)
            off.switches = off.config.suggestionsSettings()
            let field = off.field(adjustOff)
            field.type("TCK-1")
            field.idle()
            #expect(field.rows.isEmpty && extensions.read("calls.log") == nil, "turned off: nothing runs")
        }
    }

    @Test func aChangeToAPinnedExtensionTurnsItOff() throws {
        let extensions = try Extensions()
        try extensions.script("crm/contacts.sh", metadata: [], body: Self.ticketsBody)
        func bundle(_ completion: String) throws -> ScriptCommand {
            try extensions.write("crm/extension.json", #"{ "schemaVersion": 1, "name": "crm", "commands": [{ "script": "contacts.sh", "completion": "#
                                 + completion + " }] }")
            return try #require(extensions.command("contacts"))
        }
        let declared = #"{"prefix": "TCK-", "list": true"#
        let command = try bundle(declared + "}")
        guard case let .success(source)? = command.completion else { Issue.record("no source"); return }
        let approval = try #require(CompletionSourceApproval(enabling: source, of: command))
        #expect(approval.holds(for: source, of: command) && approval.hosts.isEmpty)
        #expect(approval.scriptSHA256 == ExtensionDigest.of(command) && approval.scriptSHA256 != PluginStore.sha256(of: command.file),
                "its bundle's digest, not its script's")

        for change in [#", "minChars": 3}"#, #", "refresh": "1d"}"#, #", "insert": {"default": "{match}"}}"#,
                       #", "query": true}"#, #", "compare": "exact"}"#, #", "queryMinChars": 5}"#] {
            let other = try bundle(declared + change)
            guard case let .success(changed)? = other.completion else { Issue.record("\(change)"); continue }
            #expect(!approval.holds(for: changed, of: other), "\(change)")
            #expect(approval.holds(for: changed, of: other, follows: true), "\(change): one that follows holds")
            #expect(CompletionSourceApproval.lapsed([approval], extensions: [other]) == [approval], "\(change)")
        }
        let prefixed = try bundle(#"{"prefix": "TIX-", "list": true}"#)
        guard case let .success(newPrefix)? = prefixed.completion else { Issue.record("no source with another prefix"); return }
        #expect(!approval.holds(for: newPrefix, of: prefixed))
        let same = try bundle(declared + "}")
        #expect(approval.holds(for: source, of: same) && CompletionSourceApproval.lapsed([approval], extensions: [same]).isEmpty)
        try extensions.script("crm/contacts.sh", metadata: [], body: Self.ticketsBody + "\n# 2")
        #expect(!approval.holds(for: source, of: same))
        #expect(CompletionSourceApproval.lapsed([approval], extensions: [same]) == [approval])
        var marked = approval
        marked.lapsed = true
        #expect(CompletionSourceApproval.lapsed([marked], extensions: [same]).isEmpty, "said once")
        #expect(!marked.holds(for: source, of: same, follows: true), "marked lapsed: off, whatever it is now")
        #expect(CompletionSourceApproval.lapsed([approval], extensions: []).isEmpty, "a command not there doesn't lapse")
        let single = try Self.tickets(in: extensions)
        guard case let .success(line)? = single.completion else { Issue.record("no line"); return }
        let lineApproval = try #require(CompletionSourceApproval(enabling: line, of: single))
        #expect(lineApproval.scriptSHA256 == PluginStore.sha256(of: single.file), "a single script: its file's SHA-256")
        let edited = try Self.tickets(in: extensions, declaration: Self.declaration(#", "minChars": 2"#))
        guard case let .success(editedLine)? = edited.completion else { Issue.record("no edited line"); return }
        #expect(!lineApproval.holds(for: editedLine, of: edited))
    }

    @Test func aChangedScriptOfYourOwnKeepsRunning() async throws {
        try await inEnglish {
            let extensions = try Extensions()
            let command = try Self.tickets(in: extensions)
            let (world, adjust) = Self.world(extensions, on: [command])
            try extensions.script("tickets.sh", metadata: ["schemaVersion 1", "title Tickets", Self.declaration()],
                                  body: Self.ticketsBody + "\n# changed")
            let (lapsed, followed) = (Locked<[CompletionSourceApproval]>(initialState: []), Locked<[CompletionSourceApproval]>(initialState: []))
            let field = world.field { services in
                adjust(&services)
                services.suggestions.approvalsLapsed = { found in lapsed.withLock { $0 += found } }
                services.suggestions.approvalsFollowed = { found in followed.withLock { $0 += found } }
            }
            field.type("TCK-1")
            #expect(field.settle(timeout: 15) { field.rows.map(\.text) == ["TCK-12", "TCK-17"] }, "\(field.rows.map(\.text))")
            #expect(extensions.read("calls.log") == "load|0|\n", "run as it is now")
            #expect(lapsed.withLock { $0 }.isEmpty)
            #expect(world.config.completionSources.map(\.scriptSHA256) == [""] && followed.withLock { $0 }.isEmpty,
                    "nothing of it read: \(followed.withLock { $0 })")
        }
    }

    @Test func theProgramsEnvironmentAndArguments() async throws {
        try await inEnglish {
            let extensions = try Extensions()
            try extensions.script("crm/contacts.sh", metadata: [], body: Self.ticketsBody)
            try extensions.write("crm/list.json", Self.listJSON)
            try extensions.write("crm/extension.json", #"""
                { "schemaVersion": 1, "name": "crm", "title": "CRM",
                  "preferences": [{ "name": "token", "type": "password", "title": "Token" }, { "name": "region", "type": "textfield", "default": "eu" }],
                  "commands": [{ "script": "contacts.sh", "title": "Contacts",
                                 "completion": { "prefix": "TCK-", "list": true, "query": true, "queryMinChars": 2 } }] }
                """#)
            let command = try #require(extensions.command("contacts"))
            let (world, adjust) = Self.world(extensions, on: [command])
            let field = world.field(app: SuggestionsApps.slack, adjust)
            field.type("TCK-34")
            #expect(field.settle(timeout: 15) { field.rows.map(\.text).contains("TCK-349") }, "\(field.rows.map(\.text))")
            let calls = (extensions.read("crm/calls.log") ?? "").split(separator: "\n").map(String.init)
            #expect(calls.contains("load|0|") && calls.contains("query|1|34"), "\(calls)")
            for function in ["load", "query"] {
                let env = extensions.read("crm/env-\(function).txt") ?? ""
                #expect(env.contains("ALLINONEIME_COMPLETION=\(function)\n") && env.contains("ALLINONEIME_LANGUAGE=en\n"), "\(env)")
                #expect(env.contains("ALLINONEIME_PREF_TOKEN=s3cret\n") && env.contains("ALLINONEIME_PREF_REGION=eu\n"), "\(env)")
                #expect(!env.contains("ALLINONEIME_APP") && !env.contains("ALLINONEIME_QUERY") && !env.contains("ALLINONEIME_INPUT_LANGUAGE"),
                        "\(env)")
                #expect(!env.contains("TCK-34") && !env.contains("slack"), "nothing of the field: \(env)")
            }
        }
    }

    @Test func aListLargerThanACommandsOutputLoads() async throws {
        try await inEnglish {
            let extensions = try Extensions()
            let command = try Self.tickets(in: extensions)
            let items = (1...3000).map { #"{"match": "TCK-\#($0)", "title": "Ticket number \#($0) with a long enough title"}"# }
            try extensions.write("list.json", #"{"items": ["# + items.joined(separator: ",") + "]}")
            #expect((extensions.read("list.json")?.utf8.count ?? 0) > 64 * 1024)
            let (world, adjust) = Self.world(extensions, on: [command])
            let field = world.field(adjust)
            field.type("TCK-2999")
            #expect(field.settle(timeout: 15) { world.lastStatus?.items == 3000 }, "\(String(describing: world.lastStatus))")
            #expect(field.settle { field.rows.map(\.text) == ["TCK-2999"] }, "\(field.rows.map(\.text))")
        }
    }

    @Test func aRequiredPreferenceNotSetRunsNothing() async throws {
        try await inEnglish {
            let extensions = try Extensions()
            try extensions.script("crm/contacts.sh", metadata: [], body: Self.ticketsBody)
            try extensions.write("crm/extension.json", #"""
                { "schemaVersion": 1, "name": "crm", "preferences": [{ "name": "account", "type": "textfield", "title": "Account", "required": true }],
                  "commands": [{ "script": "contacts.sh", "completion": { "prefix": "TCK-", "list": true } }] }
                """#)
            let command = try #require(extensions.command("contacts"))
            let (world, adjust) = Self.world(extensions, on: [command])
            let field = world.field(adjust)
            field.type("TCK-1")
            #expect(field.settle(timeout: 10) { world.lastStatus?.error != nil }, "\(String(describing: world.lastStatus))")
            #expect(world.lastStatus?.error == "Set “Account” in the settings first")
            #expect(extensions.read("crm/calls.log") == nil)
        }
    }

    @Test func theCallsLimits() async throws {
        try await inEnglish {
            let extensions = try Extensions()
            let command = try Self.tickets(in: extensions, declaration: Self.declaration(#", "query": true, "queryMinChars": 1"#))
            let runtime = RecordingRuntime()
            let (world, adjust) = Self.world(extensions, on: [command])
            let field = world.field { services in
                adjust(&services)
                services.suggestions.extensionRuntime = runtime
            }
            field.type("TCK-5")
            #expect(field.settle { runtime.calls.count >= 2 }, "\(runtime.calls.map(\.text))")
            let calls = runtime.calls
            let load = try #require(calls.first { $0.text == nil }), query = try #require(calls.first { $0.text != nil })
            #expect(load.call.timeout == 20 && query.call.timeout == 3 && query.text == "5")
            #expect(load.call.environment["ALLINONEIME_COMPLETION"] == "load" && query.call.environment["ALLINONEIME_COMPLETION"] == "query")
            #expect(load.call.followsChanges && load.call.scriptSHA256 == "" && world.config.completionSources.first?.scriptSHA256 == "",
                    "\(String(describing: load.call.scriptSHA256))")
        }
    }

    final class RecordingRuntime: ExtensionCompletionRuntime, @unchecked Sendable {
        private let recorded = Locked<[(call: ExtensionCompletionCall, text: String?)]>(initialState: [])
        var calls: [(call: ExtensionCompletionCall, text: String?)] { recorded.withLock { $0 } }

        func load(_ call: ExtensionCompletionCall) async throws -> Data {
            recorded.withLock { $0.append((call, nil)) }
            return Data(#"{"items": []}"#.utf8)
        }

        func query(_ text: String, _ call: ExtensionCompletionCall) async throws -> Data {
            recorded.withLock { $0.append((call, text)) }
            return Data(#"{"items": []}"#.utf8)
        }
    }

    @Test func oneProgramOfABundleAtATime() async throws {
        let extensions = try Extensions()
        let body = #"""
            dir="$(cd "$(dirname "$0")" && pwd)"
            echo "start $(basename "$0")" >> "$dir/../order.log"
            [ "$(basename "$0")" = slow.sh ] && sleep 0.6
            echo "end $(basename "$0")" >> "$dir/../order.log"
            echo '{"items": []}'
            """#
        for path in ["a/slow.sh", "a/quick.sh", "b/other.sh"] { try extensions.script(path, metadata: [], body: body) }
        try extensions.write("a/extension.json", #"""
            { "schemaVersion": 1, "name": "a", "commands": [{ "script": "slow.sh", "completion": {"prefix": "A-", "list": true} },
                                                             { "script": "quick.sh", "completion": {"prefix": "B-", "list": true} }] }
            """#)
        try extensions.write("b/extension.json", #"""
            { "schemaVersion": 1, "name": "b", "commands": [{ "script": "other.sh", "completion": {"prefix": "C-", "list": true} }] }
            """#)
        let slow = try #require(extensions.command("slow")), quick = try #require(extensions.command("quick"))
        let other = try #require(extensions.command("other"))
        func call(_ command: ScriptCommand) -> ExtensionCompletionCall {
            ExtensionCompletionCall(command: command, environment: ProcessInfo.processInfo.environment, timeout: 10,
                                    scriptSHA256: ExtensionDigest.of(command))
        }
        let runner = ExtensionCompletionRunner()
        async let first = runner.load(call(slow))
        try await Task.sleep(nanoseconds: 200_000_000)
        async let second = runner.load(call(quick))
        async let third = runner.load(call(other))
        _ = try await (first, second, third)
        let order = (extensions.read("order.log") ?? "").split(separator: "\n").map(String.init)
        let (endSlow, startQuick) = (order.firstIndex(of: "end slow.sh"), order.firstIndex(of: "start quick.sh"))
        #expect(endSlow != nil && startQuick != nil && endSlow! < startQuick!, "\(order)")
        #expect(order.firstIndex(of: "end other.sh")! < endSlow!, "another bundle's runs meanwhile: \(order)")
    }

    @Test func aCancelledCallLeavesTheLineAndAChangedScriptNeverRuns() async throws {
        let extensions = try Extensions()
        let body = #"""
            dir="$(cd "$(dirname "$0")" && pwd)"
            echo "$(basename "$0")" >> "$dir/../ran.log"
            [ "$(basename "$0")" = slow.sh ] && sleep 0.6
            echo '{"items": []}'
            """#
        for path in ["a/slow.sh", "a/quick.sh"] { try extensions.script(path, metadata: [], body: body) }
        try extensions.write("a/extension.json", #"""
            { "schemaVersion": 1, "name": "a", "commands": [{ "script": "slow.sh", "completion": {"prefix": "A-", "list": true} },
                                                             { "script": "quick.sh", "completion": {"prefix": "B-", "list": true} }] }
            """#)
        let slow = try #require(extensions.command("slow")), quick = try #require(extensions.command("quick"))
        let runner = ExtensionCompletionRunner()
        func call(_ command: ScriptCommand, sha: String? = nil) -> ExtensionCompletionCall {
            ExtensionCompletionCall(command: command, environment: ProcessInfo.processInfo.environment, timeout: 10,
                                    scriptSHA256: sha ?? ExtensionDigest.of(command))
        }
        let first = Task { try await runner.load(call(slow)) }
        try await Task.sleep(nanoseconds: 200_000_000)
        let waiting = Task { try await runner.load(call(quick)) }
        try await Task.sleep(nanoseconds: 100_000_000)
        waiting.cancel()
        await #expect(throws: CancellationError.self) { try await waiting.value }
        _ = try await first.value
        try await Task.sleep(nanoseconds: 200_000_000)
        #expect(extensions.read("ran.log") == "slow.sh\n")
        await #expect(throws: ExtensionCompletionError.scriptChanged) { try await runner.load(call(quick, sha: String(repeating: "0", count: 64))) }
        #expect(extensions.read("ran.log") == "slow.sh\n")
    }

    @Test func aCancelledProgramsTurnPassesOnceItHasExited() async throws {
        let extensions = try Extensions()
        let body = #"""
            dir="$(cd "$(dirname "$0")" && pwd)"
            name="$(basename "$0")"
            [ "$name" = slow.sh ] && trap 'sleep 0.2; echo "end $name" >> "$dir/../order.log"; exit 0' TERM
            echo "start $name" >> "$dir/../order.log"
            if [ "$name" = slow.sh ]; then sleep 10 & wait; fi
            echo "end $name" >> "$dir/../order.log"
            echo '{"items": []}'
            """#
        for path in ["a/slow.sh", "a/quick.sh"] { try extensions.script(path, metadata: [], body: body) }
        try extensions.write("a/extension.json", #"""
            { "schemaVersion": 1, "name": "a", "commands": [{ "script": "slow.sh", "completion": {"prefix": "A-", "list": true, "query": true} },
                                                             { "script": "quick.sh", "completion": {"prefix": "B-", "list": true, "query": true} }] }
            """#)
        let slow = try #require(extensions.command("slow")), quick = try #require(extensions.command("quick"))
        func call(_ command: ScriptCommand) -> ExtensionCompletionCall {
            ExtensionCompletionCall(command: command, environment: ProcessInfo.processInfo.environment, timeout: 10,
                                    scriptSHA256: ExtensionDigest.of(command))
        }
        let runner = ExtensionCompletionRunner()
        let first = Task { try await runner.query("1", call(slow)) }
        for _ in 0..<200 where !(extensions.read("order.log") ?? "").contains("start slow.sh") {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        first.cancel()
        _ = try await runner.query("2", call(quick))
        await #expect(throws: CancellationError.self) { try await first.value }
        let order = (extensions.read("order.log") ?? "").split(separator: "\n").map(String.init)
        #expect(order == ["start slow.sh", "end slow.sh", "start quick.sh", "end quick.sh"], "\(order)")
    }

    @Test func itsCacheFileGoesWithIt() throws {
        let key = CompletionSourceKey(extensionCommand: "~/.config/allinoneime/extensions/tickets.sh")
        #expect(key.isScriptExtension && key.fileName.hasPrefix("script-extensions.") && key.fileName.count == "script-extensions.".count + 16 + 5)
        #expect(CompletionSourceKey.isCacheFile(key.fileName) && CompletionSourceKey(fileName: key.fileName) == nil)
        let folder = TestScratch.temporary("extension-cache-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let other = CompletionSourceKey(extensionCommand: "team/issues")
        for name in [key.fileName, other.fileName, "notes.txt"] { try Data("{}".utf8).write(to: folder.appendingPathComponent(name)) }
        let store = SuggestionsStore()
        store.prune(keeping: [key], folder: folder)
        let done = DispatchSemaphore(value: 0)
        SuggestionsStore.disk.async { done.signal() }
        done.wait()
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: folder.path)) == [key.fileName, "notes.txt"])
    }

    @Test func theSettingsDocumentHasItsSwitch() async throws {
        let extensions = try Extensions()
        let command = try Self.tickets(in: extensions, declaration: Self.declaration(#", "query": true"#))
        try extensions.script("bad.sh", metadata: ["schemaVersion 1", #"completion {"query": true}"#], body: "echo")
        let folder = TestScratch.temporary("extension-settings-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("config.json")
        try Data(#"{"extensionFolders": ["\#(extensions.folder.path)"]}"#.utf8).write(to: url)
        let service = SettingsService(store: SettingsStore(configURL: url), platform: .mac,
                                      library: PluginLibrary(directory: folder.appendingPathComponent("plugins", isDirectory: true)),
                                      secrets: .inMemory())
        try await withInterfaceLanguage("en") {
            let field = try #require(service.document().field("extensions.completion." + command.id))
            #expect(field.kind == .toggle && field.value == .bool(true) && field.label == "Suggestions", "\(field)")
            #expect(field.help?.contains("Runs this script in the background") == true && field.help?.contains("after TCK-") == true,
                    "\(field.help ?? "")")
            #expect((try? service.set(field.id, to: .bool(false)).get()) != nil)
            let off = try Config.load(from: url)
            #expect(off.completionSourcesOff == [CompletionSourceKey(extension: command)] && off.completionSources.isEmpty)
            #expect(service.document().field(field.id)?.value == .bool(false), "turned off: kept")
            #expect((try? service.set(field.id, to: .bool(true)).get()) != nil)
            let saved = try Config.load(from: url)
            #expect(saved.completionSources.map(\.source) == [command.id] && saved.completionSources.first?.query == true)
            #expect(saved.completionSourcesOff.isEmpty, "on again: off the list")
            #expect(service.document().field(field.id)?.value == .bool(true))
            let bad = try #require(extensions.command("bad"))
            let refused = try #require(service.document().field("extensions.completion.refused." + bad.id))
            #expect(refused.help?.contains("can't query") == true, "\(refused.help ?? "")")
        }
    }
}
