import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite struct MadeScriptsTests {
    let store = MadeScripts(directory: TestScratch.temporary("made-\(UUID().uuidString)", isDirectory: true), appVersion: "0.8.2")

    func draft(_ body: String = "return input;") throws -> ScriptDraft {
        guard case let .draft(draft) = try ScriptAnswer.read(MadeScript.answer(body), typesLatin: true) else { throw URLError(.unknown) }
        return draft
    }

    var loaded: [InstalledPlugin] { PluginStore.load(from: store.directory, appVersion: "0.8.2").plugins }

    @Test func anInstalledScriptIsAnOrdinaryLocalPlugin() throws {
        try store.install(try draft(), idea: MadeScript.idea)
        let plugin = try #require(loaded.first)
        #expect(plugin.name == "shout")
        #expect(plugin.isLocal)
        let made = try #require(store.made(plugin))
        #expect(made.idea == MadeScript.idea)
        #expect(made.draft.source == (try draft()).source)
    }

    @Test func aTakenNameIsNeverOverwritten() throws {
        try store.install(try draft(), idea: MadeScript.idea)
        #expect(throws: MadeScripts.Failure.nameTaken("shout")) { try store.install(try draft("return '';"), idea: MadeScript.idea) }
        #expect(store.made(try #require(loaded.first))?.draft.source == (try draft()).source)
    }

    @Test func aChangeReplacesItAndRaisesTheVersion() throws {
        let plugin = try store.install(try draft(), idea: MadeScript.idea)
        try store.replace(try #require(store.made(plugin)), with: try draft("return input + '!';"))
        #expect(loaded.map(\.manifest.version) == ["1.0.1"])
        #expect(store.made(try #require(loaded.first))?.draft.source.contains("'!'") == true)
        #expect(try FileManager.default.contentsOfDirectory(atPath: store.directory.path) == ["shout"])
    }

    @Test func aScriptChangedMeanwhileIsLeftAlone() throws {
        let plugin = try store.install(try draft(), idea: MadeScript.idea)
        let made = try #require(store.made(plugin))
        let file = plugin.directory.appendingPathComponent(ScriptDraft.scriptFile)
        try Data("function run() { return 'mine'; }".utf8).write(to: file)
        #expect(throws: MadeScripts.Failure.changed("shout")) { try store.replace(made, with: try draft("return '';")) }
        #expect(try String(contentsOf: file, encoding: .utf8).contains("mine"))
    }

    @Test func aPluginMadeElsewhereIsNotOurs() throws {
        let plugin = try store.install(try draft(), idea: MadeScript.idea)
        try FileManager.default.removeItem(at: plugin.directory.appendingPathComponent(MadeScripts.ideaFile))
        #expect(store.made(plugin) == nil)
    }

    @Test func aTrialRunsApartAndLeavesNothing() async throws {
        let folder = TestScratch.temporary("runner-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let program = folder.appendingPathComponent("run")
        try Data("#!/bin/sh\nprintf '%s|%s|' \"$1\" \"$2\"\ncat\n".utf8).write(to: program)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        let output = try await ScriptMaker.trial(try draft(), input: "hello", executable: program.path)
        let parts = output.components(separatedBy: "|")
        #expect(parts.first == "--run-plugin")
        #expect(parts.last == "hello")
        #expect(parts.count == 3)
        #expect(!FileManager.default.fileExists(atPath: parts[1]))
        #expect(!parts[1].hasPrefix(store.directory.path))
    }

    @Test func whatIsHiddenStaysHiddenInEveryMessage() throws {
        var config = Config.default
        config.redaction.enabled = true
        let messages: [ConverseRequest.Message] = [
            .init(role: "user", text: "I type: ann@example.com"), .init(role: "assistant", text: "const a = 'ann@example.com';"),
            .init(role: "user", text: "Change it"),
        ]
        let (request, redaction) = ScriptMaker.request(messages, config: config)
        #expect(!request.messages.contains { $0.content.contains { $0.text.contains("ann@") } })
        #expect(request.system.first?.text.hasSuffix(Redaction.note) == true)
        #expect(redaction?.restore(request.messages[1].content[0].text) == "const a = 'ann@example.com';")
    }
}
