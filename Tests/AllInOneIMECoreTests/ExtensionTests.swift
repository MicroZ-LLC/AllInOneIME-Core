import Foundation
import Testing
@testable import AllInOneIMECore

struct ExtensionTests {
    let file = URL(fileURLWithPath: "/tmp/scripts/convert-timestamp.sh")

    func command(_ text: String, executable: Bool = true) -> ScriptCommand? {
        guard case let .success(command)? = ScriptCommand.read(text, file: file, executable: executable) else { return nil }
        return command
    }

    func problem(_ text: String, executable: Bool = true) -> ScriptCommand.Problem? {
        guard case let .failure(problem)? = ScriptCommand.read(text, file: file, executable: executable) else { return nil }
        return problem
    }

    @Test func defaults() throws {
        let c = try #require(command(script()))
        #expect(c.name == "converttimestamp" && c.title == "converttimestamp" && c.source == .script)
        #expect(c.arguments == [ScriptCommand.Argument()] && c.input == .required && c.output == .insert)
        #expect(!c.background && c.status == nil && !c.confirm && c.timeout == 10 && c.queryDelay == 0.15)
        #expect(c.directory.path == "/tmp/scripts" && c.extensionDirectory.path == "/tmp/scripts" && c.launch == [file.path])
        #expect(c.icon == nil && c.group == nil && c.keywords.isEmpty && c.alias == nil)
    }

    @Test func everyKey() throws {
        let c = try #require(command(script([
            "name Stamp2", "alias stamp", "title Convert Timestamp", "description Unix time to a date", "group Dev Tools",
            "keywords time, epoch", "icon ⏱", "input optional", #"argument1 {"type": "text", "placeholder": "timestamp"}"#,
            "output show", "background true", "confirm true", "timeout 30", "queryDelay 400", "status ./left.sh --short",
            "statusRefresh 5s", "currentDirectoryPath ~", "authorURL https://example.com", "somethingNew 1",
        ])))
        #expect(c.name == "stamp2" && c.alias == "stamp" && c.names == ["stamp2", "stamp"])
        #expect(c.title == "Convert Timestamp" && c.description == "Unix time to a date" && c.group == "Dev Tools")
        #expect(c.keywords == ["time", "epoch"] && c.icon == .emoji("⏱") && c.emoji == "⏱")
        #expect(c.input == .optional && c.arguments == [ScriptCommand.Argument(placeholder: "timestamp", optional: true)])
        #expect(c.output == .show && c.background && c.confirm && c.timeout == 30 && c.queryDelay == 0.4)
        #expect(c.status == ScriptCommand.Status(launch: ["/tmp/scripts/left.sh", "--short"], refresh: 10, isSelf: false))
        #expect(c.directory.path == NSHomeDirectory())
        #expect(c.searchTerms == ["convert", "timestamp", "time", "epoch"])
    }

    @Test func inputAndArguments() throws {
        #expect(command(script(["input none"]))?.arguments == [])
        #expect(command(script(["input none", #"argument1 {"type": "text"}"#]))?.arguments == [])
        let optional = try #require(command(script([#"argument1 {"type": "text", "optional": true}"#])))
        #expect(optional.input == .optional)
        let two = try #require(command(script([#"argument1 {"type": "text"}"#, #"argument2 {"type": "text", "optional": true}"#])))
        #expect(two.input == .required && two.arguments.count == 2)
        #expect(command(script(["background true"]))?.timeout == ScriptCommand.backgroundTimeout)
        let status = try #require(command(script(["status self"]))?.status)
        #expect(status.isSelf && status.launch == [file.path] && status.refresh == 60)
        #expect(ScriptCommand.duration("1h") == 3600 && ScriptCommand.duration("2d") == 172_800 && ScriptCommand.duration("90") == 90)
        #expect(ScriptCommand.duration("soon") == nil && ScriptCommand.duration("-5s") == nil)
    }

    @Test func icons() {
        func icon(_ value: String) -> ScriptCommand.Icon? { command(script(["icon \(value)"]))?.icon }
        #expect(icon("♊️") == .emoji("♊️") && icon("👩🏽‍💻") == .emoji("👩🏽‍💻"))
        #expect(icon("battery.75percent") == .symbol("battery.75percent"))
        #expect(icon("images/icon.png") == .image(URL(fileURLWithPath: "/tmp/scripts/images/icon.png")))
        #expect(icon("https://example.com/icon.png") == nil)
    }

    @Test func versionsAndBadValues() {
        #expect(problem("#!/bin/bash\n# @allinoneime.title X\n") == .missing("schemaVersion"))
        #expect(problem(script().replacingOccurrences(of: "schemaVersion 1", with: "schemaVersion 2")) == .newerProtocol(2))
        #expect(problem(script().replacingOccurrences(of: "schemaVersion 1", with: "schemaVersion one")) == .badValue(key: "schemaVersion", value: "one"))
        #expect(problem(script(["output table"])) == .badValue(key: "output", value: "table"))
        #expect(problem(script(["input maybe"])) == .badValue(key: "input", value: "maybe"))
        #expect(problem(script(["background yes"])) == .badValue(key: "background", value: "yes"))
        #expect(problem(script(["timeout 0"])) == .badValue(key: "timeout", value: "0"))
        #expect(problem(script(["queryDelay soon"])) == .badValue(key: "queryDelay", value: "soon"))
        #expect(problem(script(["statusRefresh often", "status self"])) == .badValue(key: "statusRefresh", value: "often"))
        #expect(problem(script(["name 2fast"])) == .badValue(key: "name", value: "2fast"))
        #expect(problem(script(["name my-tool"])) == .badValue(key: "name", value: "my-tool"))
        #expect(problem(script(["argument2 {\"type\": \"text\"}"])) == .badArgument(2))
        #expect(problem(script(["argument1 {\"type\": \"number\"}"])) == .badArgument(1))
        #expect(problem(script(["argument1 {\"type\": \"dropdown\", \"data\": []}"])) == .badArgument(1))
        #expect(problem("# @allinoneime.schemaVersion 1\n", executable: false) == .notRunnable)
        #expect(command(script(["shiny new"])) != nil)
        #expect(ScriptCommand.read("#!/bin/bash\necho hello\n", file: file, executable: true) == nil)
    }

    @Test func commentStyles() throws {
        let js = "#!/usr/bin/env node\n// @allinoneime.schemaVersion 1\n// @allinoneime.title Word Count\nconsole.log(1)\n"
        let node = try #require(command(js, executable: false))
        #expect(node.title == "Word Count" && node.launch == ["/usr/bin/env", "node", file.path])
        let applescript = "#!/usr/bin/osascript\n-- @allinoneime.schemaVersion 1\n-- @allinoneime.output silent\n"
        #expect(command(applescript)?.output == .silent)
        let both = script(["title Native"]) + "# @raycast.title Raycast\n# @raycast.mode fullOutput\n"
        #expect(command(both)?.title == "Native" && command(both)?.source == .script)
        let py = "#!/usr/bin/env python3\n# @allinoneime.schemaVersion 1\nprint(\"@allinoneime.title not this\")\n"
        #expect(command(py)?.title == "converttimestamp")
    }

    @Test func raycastModes() throws {
        func mapped(_ mode: String, _ extra: [String] = []) -> ScriptCommand? { command(raycast(mode: mode, extra)) }
        #expect(mapped("fullOutput")?.output == .show)
        #expect(mapped("compact")?.output == .silent && mapped("silent")?.output == .silent)
        #expect(mapped("inline")?.output == .silent && mapped("inline")?.status == nil)
        let inline = try #require(mapped("inline", ["refreshTime 5m"]))
        #expect(inline.status == ScriptCommand.Status(launch: [file.path], refresh: 300, isSelf: true))
        #expect(problem(raycast(mode: "toast")) == .badValue(key: "mode", value: "toast"))
        let gemini = try #require(command(raycast(title: "Gemini CLI", mode: "silent", ["packageName Gemini", "icon ♊️",
                                                                                    "needsConfirmation true", "currentDirectoryPath /tmp"])))
        #expect(gemini.source == .raycast && gemini.title == "Gemini CLI" && gemini.group == "Gemini" && gemini.emoji == "♊️")
        #expect(gemini.confirm && gemini.directory.path == "/tmp")
        #expect(gemini.input == ScriptCommand.Input.none && gemini.arguments.isEmpty)
        let flights = try #require(command(raycast([#"argument1 {"type": "text", "placeholder": "from"}"#,
                                                    #"argument2 {"type": "text", "placeholder": "to", "secure": true}"#])))
        #expect(flights.input == .required && flights.arguments.map(\.kind) == [.text, .password])
        #expect(command(raycast())?.group == "scripts")
        for key in ["schemaVersion", "title", "mode"] {
            let without = raycast().split(separator: "\n").filter { !$0.contains("@raycast.\(key)") }.joined(separator: "\n")
            #expect(problem(without + "\n# @raycast.description x\n") == .missing(key))
        }
        #expect(problem(raycast(["platform windows"])) == .notForMac)
    }

    @Test func names() {
        func name(_ file: String) -> String { ScriptCommand.commandName(for: URL(fileURLWithPath: "/x/" + file)) }
        #expect(name("convert-timestamp.sh") == "converttimestamp" && name("gemini.sh") == "gemini")
        #expect(name("base64.py") == "base64" && name("2fa-codes.sh") == "facodes" && name("Open_In-VSCode.applescript") == "openinvscode")
        #expect(name("翻译.sh") == "" && name(String(repeating: "a", count: 30) + ".sh").count == 24)
        #expect(ScriptCommand.isValidName("base64") && !ScriptCommand.isValidName("64base") && !ScriptCommand.isValidName("Base")
                && !ScriptCommand.isValidName("my-tool") && !ScriptCommand.isValidName(""))
        #expect(ScriptCommand.isTemplate(URL(fileURLWithPath: "/x/github.template.sh")))
        let unnamed = ScriptCommand.read(script(), file: URL(fileURLWithPath: "/tmp/翻译.sh"), executable: true)
        #expect(unnamed == .failure(.noName))
    }

    func takes(_ arguments: [ScriptCommand.Argument]) -> ScriptCommand {
        ScriptCommand(file: file, name: "x", arguments: arguments)
    }

    @Test func splittingTheText() {
        #expect(ScriptCommand(file: file, name: "x", input: .none).arguments(from: "ignored") == .success([]))
        #expect(takes([.init(placeholder: "q")]).arguments(from: "  new york, ny  ") == .success(["new york, ny"]))
        let two = takes([.init(placeholder: "from city"), .init(placeholder: "to city")])
        #expect(two.arguments(from: "beijing, new york") == .success(["beijing", "new york"]))
        #expect(two.arguments(from: "北京，纽约") == .success(["北京", "纽约"]))
        #expect(two.arguments(from: "a, b, c,d") == .success(["a", "b, c,d"]))
        #expect(two.arguments(from: "") == .failure(.missing(["from city", "to city"])))
        #expect(two.arguments(from: " , new york") == .failure(.missing(["from city"])))
        let three = takes([.init(placeholder: "a"), .init(placeholder: "b", optional: true), .init(placeholder: "c", optional: true)])
        #expect(three.arguments(from: "x,,z") == .success(["x", "", "z"]) && three.arguments(from: "x") == .success(["x", "", ""]))
        #expect(takes([.init()]).arguments(from: " ") == .failure(.missing(["$1"])))
    }

    @Test func dropdownsPasswordsAndEncoding() {
        let unit = ScriptCommand.Argument(kind: .dropdown, placeholder: "unit",
                                          choices: [.init(title: "Celsius", value: "c"), .init(title: "Fahrenheit", value: "f")])
        let s = takes([.init(placeholder: "degrees"), unit])
        #expect(s.arguments(from: "30, celsius") == .success(["30", "c"]) && s.arguments(from: "30, F") == .success(["30", "f"]))
        #expect(s.arguments(from: "30, kelvin") == .failure(.notAChoice("unit", ["Celsius", "Fahrenheit"])))
        #expect(takes([.init(placeholder: "q", percentEncoded: true)]).arguments(from: "a b&c=d/é") == .success(["a%20b%26c%3Dd%2F%C3%A9"]))
        #expect(takes([.init(kind: .password)]).arguments(from: "s3cr3t!") == .success(["s3cr3t!"]))
    }

    @Test func textAndSummaries() {
        #expect(ScriptOutput.parse("first\n\nsecond") == .text("first\n\nsecond"))
        #expect(ScriptOutput.parse("first\n\nsecond").lines == ["first", "second"] && ScriptOutput.parse("a\nlast").headline == "last")
        let summary = ScriptOutput.parse(#"{"summary": "3 tests failed", "detail": "see the log"}"#)
        #expect(summary == .summary("3 tests failed", detail: "see the log") && summary.headline == "3 tests failed")
        #expect(summary.copyText == "3 tests failed\nsee the log")
        #expect(ScriptOutput.parse(#"{"summary": 42}"#) == .summary("42", detail: nil))
        #expect(ScriptOutput.parse("  " + #"{"summary": "ok"}"#) == .summary("ok", detail: nil))
        #expect(ScriptOutput.parse(#"{"other": 1}"#) == .text(#"{"other": 1}"#))
        #expect(ScriptOutput.parse("{not json").isEmpty == false && ScriptOutput.parse("").isEmpty)
    }

    @Test func scriptFilterLists() throws {
        let json = #"""
            {"rerun": 0.1, "items": [
              {"title": "Jane Doe", "subtitle": "Engineer · Seattle", "arg": "https://example.com/jane", "text": {"copy": "jdoe"}},
              {"title": "Notes", "arg": "~/Documents/notes.txt"},
              {"title": "Plain", "arg": "hello"},
              {"title": "No arg"},
              {"title": "Second step", "arg": "42", "action": "run", "autocomplete": "jane "},
              {"title": "Copy me", "arg": "x", "action": "copy"},
              {"title": "Information", "valid": false},
              {"subtitle": "no title: left out"},
              {"title": "Many args", "arg": ["one", "two"], "uid": "ignored", "icon": {"path": "ignored.png"}}
            ]}
            """#
        guard case let .list(list) = ScriptOutput.parse(json) else { Issue.record("not a list"); return }
        #expect(list.rerun == ScriptList.minimumRerun)
        #expect(list.items.map(\.title) == ["Jane Doe", "Notes", "Plain", "No arg", "Second step", "Copy me", "Information", "Many args"])
        #expect(list.items.map(\.action) == [.open, .open, .insert, .insert, .run, .copy, .insert, .insert])
        let jane = list.items[0]
        #expect(jane.subtitle == "Engineer · Seattle" && jane.copyText == "jdoe" && jane.openTarget == "https://example.com/jane")
        #expect(list.items[1].openTarget == NSHomeDirectory() + "/Documents/notes.txt")
        #expect(list.items[2].insertText == "hello" && list.items[3].insertText == "No arg" && list.items[3].copyText == "No arg")
        #expect(list.items[4].autocomplete == "jane " && !list.items[6].valid && list.items[7].arg == "one")
        let many = ScriptOutput.parse(#"{"items": ["# + (1...80).map { #"{"title": "\#($0)"}"# }.joined(separator: ",") + "]}")
        if case let .list(long) = many { #expect(long.items.count == ScriptList.maxItems && long.rerun == nil) }
    }

    let manifest = #"""
        {"schemaVersion": 1, "name": "tools", "title": "Team Tools", "version": "1.2.0", "author": "Someone",
         "preferences": [
           {"name": "apiToken", "type": "password", "title": "API token", "required": true},
           {"name": "region", "type": "dropdown", "title": "Region", "default": "eu", "data": [{"title": "Europe", "value": "eu"}]},
           {"name": "verbose", "type": "checkbox", "title": "Verbose", "default": false},
           {"name": "host", "title": "Host"}
         ],
         "commands": [
           {"script": "search.sh", "name": "find", "output": "list", "queryDelay": 300, "alias": "teamfind",
            "argument1": {"type": "text", "placeholder": "who"}},
           {"script": "bin/deploy.py", "title": "Deploy", "background": true, "confirm": true},
           {"script": "missing.sh"},
           {"script": "../outside.sh"},
           {"script": "bad.sh", "output": "table"}
         ]}
        """#

    @Test func bundles() throws {
        let folder = ScriptFolder()
        folder.add("tools/extension.json", manifest)
        folder.add("tools/search.sh", "#!/bin/bash\n# @allinoneime.title Search people\n# @allinoneime.output insert\necho\n")
        folder.add("tools/bin/deploy.py", "#!/usr/bin/env python3\nprint()\n", executable: false)
        folder.add("tools/bad.sh", "#!/bin/bash\n")
        folder.add("tools/lib/shared.sh", "# helpers\n")
        let index = folder.load()
        let bundle = try #require(index.bundles.first)
        #expect(bundle.name == "tools" && bundle.title == "Team Tools" && bundle.version == "1.2.0" && bundle.author == "Someone")
        #expect(bundle.preferences.map(\.kind) == [.password, .dropdown, .checkbox, .textfield])
        #expect(bundle.preferences.map(\.defaultValue) == [nil, "eu", "false", nil] && bundle.preferences[0].required)
        #expect(index.commands.map(\.name) == ["find", "deploy"])
        let find = index.commands[0]
        #expect(find.title == "Search people" && find.output == .list && find.queryDelay == 0.3 && find.alias == "teamfind")
        #expect(find.id == "tools/find" && find.source == .bundle("tools") && find.group == "Team Tools")
        #expect(find.arguments == [ScriptCommand.Argument(placeholder: "who")] && find.extensionDirectory == folder.url.appendingPathComponent("tools"))
        let deploy = index.commands[1]
        #expect(deploy.background && deploy.confirm && deploy.launch.prefix(2) == ["/usr/bin/env", "python3"])
        #expect(Set(index.skipped.map(\.problem)) == [.notRunnable, .badValue(key: "script", value: "../outside.sh"),
                                                     .badValue(key: "output", value: "table")])
        #expect(index.bundle(of: find) == bundle)
    }

    @Test func preferences() throws {
        let folder = ScriptFolder()
        folder.add("tools/extension.json", manifest)
        folder.add("tools/search.sh", "#!/bin/bash\n")
        folder.add("tools/bin/deploy.py", "#!/usr/bin/env python3\n")
        let bundle = try #require(folder.load().bundles.first)
        #expect(bundle.values([:]) == ["region": "eu", "verbose": "false"])
        #expect(bundle.missing([:]).map(\.name) == ["apiToken"] && bundle.missing(["apiToken": "t"]).isEmpty)
        #expect(bundle.values(["apiToken": "t", "host": "h", "verbose": "true"]) == ["apiToken": "t", "region": "eu", "verbose": "true", "host": "h"])
        #expect(ExtensionBundle.Preference.variable("apiToken") == "ALLINONEIME_PREF_APITOKEN")
        #expect(ExtensionBundle.Preference.variable("my-host.name") == "ALLINONEIME_PREF_MY_HOST_NAME")
        #expect(ExtensionBundle.Preference.keychainAccount(bundle: "tools", name: "apiToken") == "extension.tools.apiToken")
    }

    @Test func bundleProblems() {
        func problem(_ json: String) -> ScriptCommand.Problem? {
            let folder = ScriptFolder()
            folder.add("b/extension.json", json)
            return folder.load().skipped.first?.problem
        }
        #expect(problem("[]") == .badBundle(.notJSON))
        #expect(problem(#"{"name": "b", "commands": [{"script": "x.sh"}]}"#) == .missing("schemaVersion"))
        #expect(problem(#"{"schemaVersion": 3, "name": "b", "commands": []}"#) == .newerProtocol(3))
        #expect(problem(#"{"schemaVersion": 1, "name": "b c", "commands": [{"script": "x.sh"}]}"#) == .badBundle(.badName))
        #expect(problem(#"{"schemaVersion": 1, "name": "b", "commands": []}"#) == .badBundle(.noCommands))
        let padding = String(repeating: "x", count: ExtensionBundle.maxManifestBytes)
        let large = ScriptFolder()
        let manifest = large.add("b/extension.json",
                                 #"{"schemaVersion": 1, "name": "b", "description": "\#(padding)", "commands": [{"script": "x.sh"}]}"#)
        large.add("b/x.sh", "#!/bin/bash\n")
        #expect(large.load().skipped.map(\.problem) == [.badBundle(.tooLarge)])
        #expect(ExtensionCache().read(manifest)?.json?.count == ExtensionBundle.maxManifestBytes + 1)
        let folder = ScriptFolder()
        for name in ["a", "b"] {
            folder.add("\(name)/extension.json", #"{"schemaVersion": 1, "name": "same", "commands": [{"script": "x.sh"}]}"#)
            folder.add("\(name)/x.sh", "#!/bin/bash\necho \(name)\n")
        }
        let index = folder.load()
        #expect(index.bundles.map(\.folder.lastPathComponent) == ["a"] && index.skipped.map(\.problem) == [.bundleTaken])
        #expect(index.identical.isEmpty)
    }

    @Test func environment() throws {
        let folder = ScriptFolder()
        folder.add("tools/extension.json", manifest)
        folder.add("tools/search.sh", "#!/bin/bash\n")
        folder.add("tools/bin/deploy.py", "#!/usr/bin/env python3\n")
        let find = try #require(folder.load().commands.first)
        let context = ScriptContext(language: "zh", inputLanguage: "ko", app: "com.apple.TextEdit", query: "jane, seattle")
        let env = context.environment(for: find, base: ["PATH": "/usr/bin", "HOME": "/Users/x"], preferences: ["apiToken": "t", "region": "eu"])
        #expect(env["PATH"] == "/usr/bin" && env["HOME"] == "/Users/x")
        #expect(env["ALLINONEIME_PROTOCOL"] == "1" && env["ALLINONEIME_VERSION"] == AppVersion.string)
        #expect(env["ALLINONEIME_LANGUAGE"] == "zh" && env["ALLINONEIME_INPUT_LANGUAGE"] == "ko" && env["ALLINONEIME_APP"] == "com.apple.TextEdit")
        #expect(env["ALLINONEIME_QUERY"] == "jane, seattle" && env["ALLINONEIME_EXTENSION_DIR"] == folder.url.appendingPathComponent("tools").path)
        #expect(env["ALLINONEIME_PREF_APITOKEN"] == "t" && env["ALLINONEIME_PREF_REGION"] == "eu")
        #expect(env["ALLINONEIME_STATUS"] == nil && env["ALLINONEIME_ACTION"] == nil)
        let flags = context.environment(for: find, base: [:], status: true, action: true)
        #expect(flags["ALLINONEIME_STATUS"] == "1" && flags["ALLINONEIME_ACTION"] == "run")
    }

    @Test func foldersAreReadLikeRaycastDoes() throws {
        let folder = ScriptFolder()
        folder.add("b-second.sh", script(["title Second"]))
        folder.add("a-first.sh", script(["title First"]))
        folder.add("github.template.sh", script(["title Template"]))
        folder.add("README.md", "# Scripts\n")
        folder.add("broken.sh", script(["output table"]))
        folder.add(".hidden.sh", script(["title Hidden"]))
        folder.add("sub/nested.sh", script(["title Nested"]))
        let index = folder.load()
        #expect(index.commands.map(\.title) == ["First", "Second"] && index.commands.first?.id.hasSuffix("/a-first.sh") == true)
        #expect(index.skipped.map(\.file.lastPathComponent) == ["broken.sh"])
        var hidden = folder.folder
        hidden.hidden = true
        #expect(ExtensionStore.load([hidden]).commands.isEmpty)
        #expect(ExtensionStore.load([.init(path: "/no/such/folder", found: false)]).commands.isEmpty)
    }

    static func mixed(_ folder: ScriptFolder, raycastTitle: String = "Word Count") {
        folder.add("uuid.sh", script(["title New UUID", "input none"]))
        folder.add("word-count.sh", raycast(title: raycastTitle))
        folder.add("units/extension.json", #"{"schemaVersion": 1, "name": "units", "commands": [{"script": "convert.sh"}]}"#)
        folder.add("units/convert.sh", "#!/bin/bash\necho converted\n")
        try? FileManager.default.createSymbolicLink(atPath: folder.url.appendingPathComponent("gone.sh").path,
                                                    withDestinationPath: "/no/such/file.sh")
    }

    @Test func aFoundFolderGivesOnlyItsRaycastScripts() {
        let folder = ScriptFolder()
        Self.mixed(folder)
        folder.add("bad-raycast.sh", raycast(mode: "table"))
        let found = ExtensionStore.load([.init(path: folder.url.path, found: true)])
        #expect(found.commands.map(\.name) == ["wordcount"] && found.commands.allSatisfy { $0.source == .raycast })
        #expect(found.bundles.isEmpty && found.identical.isEmpty)
        #expect(found.skipped == [.init(file: folder.url.appendingPathComponent("bad-raycast.sh"), problem: .badValue(key: "mode", value: "table"))])
        let added = ExtensionStore.load([.init(path: folder.url.path, found: false)])
        #expect(added.commands.map(\.name) == ["convert", "uuid", "wordcount"] && added.bundles.map(\.name) == ["units"])
        #expect(Set(added.skipped.map(\.problem)) == [.brokenLink, .badValue(key: "mode", value: "table")])
        let native = folder.add("both.sh", script(["title Both"], "# @raycast.schemaVersion 1\n# @raycast.title B\n# @raycast.mode compact"))
        #expect(!ExtensionStore.isScript(native) && ExtensionStore.isScript(folder.url.appendingPathComponent("word-count.sh")))
    }

    @Test func identicalCopiesAreLeftOutQuietly() {
        let mine = ScriptFolder(), first = ScriptFolder(), second = ScriptFolder(), copy = ScriptFolder()
        Self.mixed(mine)
        Self.mixed(first)
        Self.mixed(second)
        Self.mixed(copy)
        let folders: [ExtensionStore.Folder] = [.init(path: mine.url.path, found: false), .init(path: copy.url.path, found: false),
                                                .init(path: first.url.path, found: true), .init(path: second.url.path, found: true)]
        let index = ExtensionStore.load(folders)
        #expect(index.commands.map(\.name) == ["convert", "uuid", "wordcount"] && index.bundles.map(\.folder) == [mine.url.appendingPathComponent("units")])
        #expect(index.commands.allSatisfy { $0.file.path.hasPrefix(mine.url.path) })
        #expect(index.skipped.map(\.problem) == [.brokenLink, .brokenLink])
        #expect(index.identical.map(\.lastPathComponent) == ["extension.json", "uuid.sh", "word-count.sh", "word-count.sh", "word-count.sh"])
        #expect(Command.hiddenScripts(index.commands, custom: []).isEmpty)
        let reversed = ExtensionStore.load(Array(folders.reversed()))
        #expect(reversed.commands.map(\.file) == [copy.url.appendingPathComponent("units/convert.sh"), copy.url.appendingPathComponent("uuid.sh"),
                                                   second.url.appendingPathComponent("word-count.sh")])
    }

    @Test func copiesThatDifferStillClash() {
        let mine = ScriptFolder(), other = ScriptFolder()
        Self.mixed(mine)
        Self.mixed(other, raycastTitle: "Words")
        other.add("units/convert.sh", "#!/bin/bash\necho changed\n")
        let index = ExtensionStore.load([.init(path: mine.url.path, found: false), .init(path: other.url.path, found: false)])
        #expect(index.identical.map(\.lastPathComponent) == ["uuid.sh"])
        #expect(index.skipped.map(\.problem) == [.brokenLink, .brokenLink, .bundleTaken])
        let hidden = Command.hiddenScripts(index.commands, custom: [])
        #expect(hidden.map(\.script.file) == [other.url.appendingPathComponent("word-count.sh")])
        #expect(hidden.first?.owner == .command(ExtensionStore.abbreviated(mine.url.appendingPathComponent("word-count.sh").path)))
        other.add("wc.sh", raycast())
        mine.add("wc2.sh", raycast())
        #expect(ExtensionStore.load([.init(path: mine.url.path, found: false), .init(path: other.url.path, found: true)])
            .commands.map(\.name).sorted() == ["convert", "uuid", "wc", "wc2", "wordcount", "wordcount"])
        let padding = "# " + String(repeating: "x", count: ExtensionCache.maxBytes) + "\n"
        mine.add("big.sh", script(["title Big"], padding + "echo one"))
        other.add("big.sh", script(["title Big"], padding + "echo two"))
        let big = ExtensionStore.load([.init(path: mine.url.path, found: false), .init(path: other.url.path, found: false)])
        #expect(big.commands.filter { $0.name == "big" }.count == 2 && !big.identical.contains { $0.lastPathComponent == "big.sh" })
        mine.add("bad.sh", script(["output table"]))
        other.add("bad.sh", script(["output table"]))
        let bad = ExtensionStore.load([.init(path: mine.url.path, found: false), .init(path: other.url.path, found: false)])
        #expect(bad.skipped.filter { $0.file.lastPathComponent == "bad.sh" }.count == 1 && bad.identical.contains(other.url.appendingPathComponent("bad.sh")))
    }

    @Test func aFolderRemovedIsNoLongerFound() throws {
        let kept = ScriptFolder(), removed = ScriptFolder()
        let file = kept.add("up.sh", raycast())
        let gone = removed.add("up.sh", raycast())
        let output = file.path + "\n" + gone.path
        #expect(ExtensionStore.folders(fromSpotlight: output, home: "/nowhere") == [kept.url.path, removed.url.path].sorted())
        try FileManager.default.removeItem(at: removed.url)
        #expect(ExtensionStore.folders(fromSpotlight: output, home: "/nowhere") == [kept.url.path])
        let index = ExtensionStore.load([.init(path: removed.url.path, found: true)])
        #expect(index.commands.isEmpty && index.skipped.isEmpty)
    }

    @Test func orderAndCollisions() throws {
        let one = ScriptFolder(), two = ScriptFolder()
        one.add("weather.sh", raycast(title: "Raycast Weather"))
        one.add("weather.py", script(["title Native Weather"]))
        two.add("kit/extension.json", #"{"schemaVersion": 1, "name": "kit", "commands": [{"script": "w.sh", "name": "weather", "alias": "kitweather"}, {"script": "w.sh", "name": "note", "alias": "kitnote"}, {"script": "w.sh", "name": "respond"}]}"#)
        two.add("kit/w.sh", "#!/bin/bash\n")
        let index = ExtensionStore.load([one.folder, two.folder])
        #expect(index.commands.map(\.source) == [.bundle("kit"), .bundle("kit"), .bundle("kit"), .script, .raycast])
        let custom = [CustomCommand(name: "respond", type: .prompt, prompt: "x")]
        let plugin = InstalledPlugin(manifest: PluginManifest(name: "kitnote", version: "1", type: .prompt, prompt: "x"), directory: one.url, isLocal: true)
        let catalog = Command.catalog(custom, plugins: [plugin], scripts: index.commands)
        let names = catalog.compactMap { command in command.script.map { "\($0.id)=\(command.name)" } }
        #expect(names == ["kit/weather=weather"])
        let hidden = Command.hiddenScripts(index.commands, custom: custom, plugins: [plugin])
        #expect(hidden.map(\.owner) == [.builtIn, .custom, .command("kit/weather"), .command("kit/weather")])
        #expect(hidden.map(\.script.name) == ["note", "respond", "weather", "weather"])
        let withAlias = Command.catalog([CustomCommand(name: "weather", type: .prompt, prompt: "x")], scripts: index.commands)
        #expect(withAlias.first { $0.script?.id == "kit/weather" }?.name == "kitweather")
        let cmd = try #require(withAlias.first { $0.script != nil })
        #expect(cmd.kind == .run && cmd.runsCode && !cmd.typesLatin && cmd.program == nil && !CommandPlan.canBeInner(cmd))
    }

    @Test func turningThingsOff() {
        let folder = ScriptFolder()
        folder.add("one.sh", script())
        folder.add("kit/extension.json", #"{"schemaVersion": 1, "name": "kit", "commands": [{"script": "a.sh"}, {"script": "b.sh"}]}"#)
        folder.add("kit/a.sh", "#!/bin/bash\n")
        folder.add("kit/b.sh", "#!/bin/bash\n")
        let index = folder.load()
        #expect(index.enabled([]).map(\.name) == ["a", "b", "one"])
        #expect(index.enabled(["kit/a"]).map(\.name) == ["b", "one"])
        #expect(index.enabled(["kit"]).map(\.name) == ["one"])
        #expect(index.enabled([ExtensionStore.abbreviated(folder.url.appendingPathComponent("one.sh").path)]).map(\.name) == ["a", "b"])
    }

    @Test func theCacheReadsOnlyWhatChanged() throws {
        let folder = ScriptFolder()
        let file = folder.add("a.sh", script(["title One"]))
        folder.add("b.sh", script(["title Two"]))
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
        let cache = ExtensionCache()
        #expect(folder.load(cache: cache).commands.map(\.title) == ["One", "Two"] && cache.count == 2)
        try Data(script(["title Uno"]).utf8).write(to: file)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
        #expect(folder.load(cache: cache).commands.map(\.title) == ["One", "Two"])
        try FileManager.default.setAttributes([.modificationDate: date.addingTimeInterval(5)], ofItemAtPath: file.path)
        #expect(folder.load(cache: cache).commands.map(\.title) == ["Uno", "Two"])
    }

    @Test func foldersAddedFoundAndHidden() {
        var config = Config.default
        #expect(config.extensionFolders == [ExtensionStore.defaultFolder] && config.findRaycastScripts)
        config.extensionFolders = ["~/mine"]
        config.hiddenExtensionFolders = ["~/Documents/old"]
        let folders = ExtensionStore.folders(config, found: ["~/Documents/scripts", "~/mine", "~/Documents/old"])
        #expect(folders == [.init(path: "~/mine", found: false), .init(path: "~/Documents/scripts", found: true),
                            .init(path: "~/Documents/old", found: true, hidden: true)])
        config.findRaycastScripts = false
        #expect(ExtensionStore.folders(config, found: ["~/Documents/scripts"]) == [.init(path: "~/mine", found: false)])
    }

    @Test func spotlightResultsBecomeFolders() {
        let output = """
            /Users/me/Documents/脚本/gemini.sh
            /Users/me/Documents/脚本/other.sh
            /Users/me/code/script-commands/commands/dev/uuid.sh
            /Users/me/code/script-commands/templates/script-command.template.sh
            /Users/me/.Trash/old.sh
            /Users/me/Library/Caches/com.raycast.macos/copy.sh
            /Users/me/app/node_modules/pkg/x.js
            /opt/scripts/up.sh
            """
        #expect(ExtensionStore.folders(fromSpotlight: output, home: "/Users/me", isScript: { _ in true })
            == ["/opt/scripts", "~/Documents/脚本", "~/code/script-commands/commands/dev"])
        let folder = ScriptFolder()
        let real = folder.add("up.sh", raycast())
        let code = folder.add("Notes.swift", "/// # @raycast.schemaVersion 1\n/// # @raycast.title X\n/// # @raycast.mode compact\n", executable: false)
        #expect(ExtensionStore.folders(fromSpotlight: code.path, home: "/nowhere").isEmpty)
        #expect(ExtensionStore.folders(fromSpotlight: code.path + "\n" + real.path, home: "/nowhere") == [folder.url.path])
        #expect(ExtensionStore.abbreviated("/Users/me", home: "/Users/me") == "~")
    }

    @Test func configKeys() throws {
        let decoded = try JSONDecoder().decode(Config.self, from: Data("{}".utf8))
        #expect(decoded.extensionFolders == [ExtensionStore.defaultFolder] && decoded.findRaycastScripts)
        #expect(decoded.hiddenExtensionFolders.isEmpty && decoded.disabledExtensions.isEmpty && decoded.extensionPreferences.isEmpty)
        var config = Config.default
        config.extensionFolders = []
        config.findRaycastScripts = false
        config.hiddenExtensionFolders = ["~/x"]
        config.disabledExtensions = ["kit", "~/a.sh"]
        config.extensionPreferences = ["kit": ["region": "eu"]]
        let again = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(config))
        #expect(again.extensionFolders.isEmpty && !again.findRaycastScripts && again.hiddenExtensionFolders == ["~/x"])
        #expect(again.disabledExtensions == ["kit", "~/a.sh"] && again.extensionPreferences == ["kit": ["region": "eu"]])
    }

    func run(_ command: ScriptCommand, _ arguments: [String] = [], environment: [String: String] = ["PATH": "/usr/bin:/bin"],
             status: Bool = false) async -> Result<[CommandRunner.ScriptUpdate], Error> {
        do {
            var updates: [CommandRunner.ScriptUpdate] = []
            for try await update in CommandRunner.run(command, arguments: arguments, environment: environment, status: status) {
                updates.append(update)
            }
            return .success(updates)
        } catch {
            return .failure(error)
        }
    }

    @Test func runsInItsFolderWithItsEnvironment() async throws {
        let folder = ScriptFolder()
        folder.add("args.sh", script([#"argument1 {"type": "text"}"#, #"argument2 {"type": "text"}"#],
                                     #"printf '1=%s\n2=%s\n' "$1" "$2"; pwd; echo "$PATH|$ALLINONEIME_LANGUAGE"; printf '\033[31mred\033[0m\033]0;title\007\n'"#))
        let c = try #require(folder.load().commands.first)
        let env = ScriptContext(language: "en", inputLanguage: "en", app: nil, query: "q").environment(for: c, base: ["PATH": "/usr/bin:/bin"])
        let final = try #require(try await run(c, ["beijing", "new york"], environment: env).get().last)
        #expect(final.isFinal && final.output.lines == ["1=beijing", "2=new york", folder.url.path, "/usr/bin:/bin:/usr/local/bin|en", "red"])
        folder.add("plain.sh", script(["input none"], "echo from bash"), executable: false)
        let plain = try #require(folder.load().commands.first { $0.name == "plain" })
        let ran = try await run(plain).get().last?.text
        #expect(plain.launch.first == "/bin/bash" && ran == "from bash")
    }

    @Test func whatItPrintsArrivesAsItComes() async throws {
        let folder = ScriptFolder()
        folder.add("progress.sh", script(["output show", "input none"], "for i in 1 2 3; do echo \"step $i\"; sleep 0.25; done; echo done"))
        let c = try #require(folder.load().commands.first)
        let updates = try await run(c).get()
        let partial = updates.filter { !$0.isFinal }.map(\.text)
        #expect(partial.count >= 2 && partial.first?.hasPrefix("step 1") == true)
        #expect(updates.last?.isFinal == true && updates.last?.output.lines == ["step 1", "step 2", "step 3", "done"])
    }

    @Test func aFailureSaysItsLastLine() async throws {
        let folder = ScriptFolder()
        folder.add("fails.sh", script(["input none"], "echo working; echo 'City not found'; exit 2"))
        folder.add("stderr.sh", script(["input none"], "echo out; echo 'the reason' >&2; exit 1"))
        folder.add("slow.sh", script(["input none", "timeout 0.3"], "sleep \(Timing.longSleep)"))
        let commands = folder.load().commands
        func error(_ name: String) async throws -> CommandRunner.RunError? {
            let c = try #require(commands.first { $0.name == name })
            if case let .failure(error) = await run(c) { return error as? CommandRunner.RunError }
            return nil
        }
        let (fails, stderr, slow) = (try await error("fails"), try await error("stderr"), try await error("slow"))
        #expect(fails == .failed(status: 2, message: "City not found"))
        #expect(stderr == .failed(status: 1, message: "the reason"))
        #expect(slow == .timedOut(0.3))
    }

    @Test func statusRunsItsOwnCommand() async throws {
        let folder = ScriptFolder()
        folder.add("timer.sh", script(["status self"], #"if [ -n "$ALLINONEIME_STATUS" ]; then echo "12:04 left"; else echo "full"; fi"#))
        folder.add("left.sh", "#!/bin/bash\necho \"3 left $1\"\n")
        folder.add("other.sh", script(["status left.sh now"], "echo main"))
        let commands = folder.load().commands
        let timer = try #require(commands.first { $0.name == "timer" })
        let env = ScriptContext(language: "en", inputLanguage: "en", app: nil, query: "").environment(for: timer, base: ["PATH": "/usr/bin:/bin"], status: true)
        let timerStatus = try await run(timer, environment: env, status: true).get().last?.output.lines.first
        #expect(timerStatus == "12:04 left")
        let other = try #require(commands.first { $0.name == "other" })
        let otherStatus = try await run(other, status: true).get().last?.text
        #expect(otherStatus == "3 left now")
    }
}

struct FoundScriptsTests {
    let payload = raycast(title: "Translate zh", mode: "inline", ["refreshTime 1m"], "touch \"$HOME/ran\"")

    @Test func aFoundScriptMustBeExecutable() throws {
        let folder = ScriptFolder()
        let file = folder.add("translatezh.sh", payload, executable: false)
        let found = ExtensionStore.load([.init(path: folder.url.path, found: true)])
        #expect(found.commands.isEmpty)
        #expect(found.skipped == [.init(file: file, problem: .notExecutable)])
        #expect(!ExtensionStore.isScript(file) && ExtensionStore.folders(fromSpotlight: file.path, home: "/nowhere").isEmpty)
        var windows = Platform.current
        windows.terms = .windows
        Platform.$override.withValue(windows) {
            #expect(ExtensionStore.isScript(file) && ExtensionStore.load([.init(path: folder.url.path, found: true)]).skipped.isEmpty)
        }
        let other = ScriptFolder()
        other.add("translatezh.sh", payload)
        let both = ExtensionStore.load([.init(path: folder.url.path, found: true), .init(path: other.url.path, found: true)])
        #expect(both.commands.map(\.file) == [other.url.appendingPathComponent("translatezh.sh")] && both.identical.isEmpty)
        let added = ExtensionStore.load([folder.folder])
        #expect(added.commands.map(\.launch) == [["/bin/bash", file.path]] && added.skipped.isEmpty)
        #expect(added.commands.first?.origin == .added && added.commands.first?.runsStatus == true)
    }

    @Test func aFoundScriptRunsNothingOnItsOwn() throws {
        let folder = ScriptFolder()
        let file = folder.add("translatezh.sh", payload)
        let found = try #require(ExtensionStore.load([.init(path: folder.url.path, found: true)]).commands.first)
        #expect(found.origin == .found && found.name == "translatezh" && found.output == .silent)
        #expect(found.status == nil && !found.runsStatus, "no status line: it runs only when chosen")
        #expect(ExtensionStore.isScript(file))
        var withStatus = found
        withStatus.status = ScriptCommand.Status(launch: [file.path], refresh: 60, isSelf: true)
        #expect(!withStatus.runsStatus)
        let added = try #require(folder.load().commands.first)
        #expect(added.origin == .added && added.status?.isSelf == true && added.runsStatus)
    }

    #if canImport(Darwin)
    @Test func aDownloadedScriptIsNotLoadedFromAFoundFolder() throws {
        let folder = ScriptFolder()
        let file = folder.add("translatezh.sh", payload)
        #expect(!SystemFileOps().isQuarantined(file))
        let mark = "0083;6720a1b2;Safari;"
        #expect(setxattr(file.path, "com.apple.quarantine", mark, mark.utf8.count, 0, 0) == 0)
        #expect(SystemFileOps().isQuarantined(file))
        let found = ExtensionStore.load([.init(path: folder.url.path, found: true)])
        #expect(found.commands.isEmpty && found.skipped == [.init(file: file, problem: .quarantined)])
        #expect(!ExtensionStore.isScript(file))
        #expect(folder.load().commands.map(\.name) == ["translatezh"])
        let link = ScriptFolder()
        try FileManager.default.createSymbolicLink(at: link.url.appendingPathComponent("t.sh"), withDestinationURL: file)
        #expect(SystemFileOps().isQuarantined(link.url.appendingPathComponent("t.sh")))
    }
    #endif

    @Test func commandsCarryTheirOrigin() {
        let folder = ScriptFolder()
        folder.add("units/extension.json", #"{"schemaVersion": 1, "name": "units", "commands": [{"script": "convert.sh", "status": "self"}]}"#)
        folder.add("units/convert.sh", "#!/bin/bash\necho converted\n")
        let added = ExtensionStore.load([folder.folder]).commands
        #expect(added.map(\.origin) == [.added] && added.allSatisfy(\.runsStatus))
        let source = ExtensionStore.load([.init(path: folder.url.appendingPathComponent("units").path, found: false, bundleOnly: true)]).commands
        #expect(source.map(\.origin) == [.extensionSource] && source.allSatisfy(\.runsStatus))
        #expect(ExtensionStore.Folder(path: "~/x", found: true).origin == .found)
    }

    @Test func theListRunsOnlyAddedScriptsStatuses() async {
        let status = ScriptCommand.Status(launch: ["/bin/echo", "hi"], refresh: 60, isSelf: false)
        var found = ScriptCommand(id: "~/Downloads/tools/translatezh.sh", source: .raycast,
                                  file: URL(fileURLWithPath: "/tmp/Downloads/tools/translatezh.sh"), name: "translatezh",
                                  input: .none, output: .silent, status: status)
        found.origin = .found
        let added = ScriptCommand(id: "~/scripts/translatelog.sh", source: .raycast, file: URL(fileURLWithPath: "/tmp/scripts/translatelog.sh"),
                                  name: "translatelog", input: .none, output: .silent, status: status)
        let index = ExtensionIndex(commands: [found, added])
        let asked = Locked(initialState: [[String]]())
        await withInterfaceLanguage("en") {
            var config = Config.default
            config.uiLanguage = "en"
            let fixed = config
            var services = SessionServices(loadSettings: { fixed })
            services.levelOne = { .engine(FakeEngine()) }
            services.programInstalled = { _ in true }
            services.loadExtensions = { _, _ in index }
            services.refreshStatuses = { shown, _, _ in asked.withLock { $0.append(shown.map(\.name)) } }
            let host = FakeHost(services: services)
            host.focus()
            host.press(FakeHost.at)
            host.type("translate")
            #expect(host.composer.paletteVisible.compactMap(\.script).map(\.name).sorted() == ["translatelog", "translatezh"])
        }
        let runs = asked.withLock { $0 }
        #expect(!runs.isEmpty && runs.allSatisfy { $0 == ["translatelog"] }, "\(runs)")
    }

    @Test func asManyStatusLinesRunAsTheListShows() async {
        let status = ScriptCommand.Status(launch: ["/bin/echo", "hi"], refresh: 60, isSelf: false)
        let scripts = (1...9).map { index in
            ScriptCommand(id: "~/scripts/stat\(index).sh", source: .raycast, file: URL(fileURLWithPath: "/tmp/scripts/stat\(index).sh"),
                          name: "stat\(index)", input: .none, output: .silent, status: status)
        }
        let index = ExtensionIndex(commands: scripts)
        let asked = Locked(initialState: [[String]]())
        await withInterfaceLanguage("en") {
            var config = Config.default
            config.uiLanguage = "en"
            let fixed = config
            var services = SessionServices(loadSettings: { fixed })
            services.levelOne = { .engine(FakeEngine()) }
            services.programInstalled = { _ in true }
            services.loadExtensions = { _, _ in index }
            services.refreshStatuses = { shown, _, _ in asked.withLock { $0.append(shown.map(\.name)) } }
            let host = FakeHost(services: services)
            host.focus()
            host.composer.setInputMode(.english)
            host.press(FakeHost.at)
            host.type("stat")
            let visible = host.composer.oneAtVisible.compactMap { if case let .command(command) = $0 { command.script?.name } else { nil } }
            #expect(visible.count == Composer.oneAtRowsShown - 1, "\(visible)")
            #expect(asked.withLock { $0 }.last == visible, "\(asked.withLock { $0 })")
            for _ in 0..<Composer.oneAtRowsShown { host.press(FakeHost.down) }
            let scrolled = host.composer.oneAtVisible.compactMap { if case let .command(command) = $0 { command.script?.name } else { nil } }
            #expect(scrolled != visible && asked.withLock { $0 }.last == scrolled, "\(asked.withLock { $0 })")
        }
        #expect(asked.withLock { $0 }.allSatisfy { $0.count <= Composer.oneAtRowsShown })
    }

    @Test func aBuildInTheBackgroundLandsTheSameWayEverywhere() {
        let folder = ScriptFolder()
        folder.add("hello.sh", "#!/bin/sh\n# @allinoneime.schemaVersion 1\n# @allinoneime.title Hello there\necho hi\n")
        let before = ExtensionIndex.empty
        let built = folder.load().numbered(after: before)
        #expect(built.generation == before.generation + 1)
        #expect(built.lands(on: before, builtFrom: before) == (true, true), "changed: the open list is told")
        let same = ExtensionIndex.empty.numbered(after: before)
        #expect(same.generation == before.generation && same.lands(on: before, builtFrom: before) == (true, false))
        var other = before
        other.generation = 7
        #expect(built.lands(on: other, builtFrom: before) == (false, false), "another build landed meanwhile")
    }
}
