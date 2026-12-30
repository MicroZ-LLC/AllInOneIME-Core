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

    @Test func aScriptMayTakeLongerToWriteThanATranslation() {
        var config = Config.default
        #expect(ScriptMaker.patient(config).timeoutSeconds == ScriptMaker.shortestTimeout)
        config.timeoutSeconds = 300
        #expect(ScriptMaker.patient(config).timeoutSeconds == 300)
        #expect(ScriptMaker.patientClient().session.configuration.timeoutIntervalForResource == ScriptMaker.longestAnswer)
        #expect(ChatClient().session.configuration.timeoutIntervalForResource == 120)
    }

    @Test func theExamplesMarkedInTheEditorAreKeptWithTheScript() throws {
        let plugin = try store.install(try draft(), idea: MadeScript.idea)
        var idea = MadeScript.idea
        idea.checks = [ScriptCheck(typed: "a", wanted: "A")]
        try store.replace(try #require(store.made(plugin)), with: try draft("return input;"), idea: idea)
        #expect(store.made(try #require(loaded.first))?.idea.checks == idea.checks)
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

    @Test func aTrialsErrorComesBackUncut() async throws {
        let folder = TestScratch.temporary("runner-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let program = folder.appendingPathComponent("run")
        try Data("#!/bin/sh\ncat >&2\nexit 1\n".utf8).write(to: program)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        let typed = String(repeating: "word ", count: 57) + "sk-ant-api03-EXAMPLEEXAMPLE1234567890abcdefEXAMPLE"
        await #expect(throws: CommandRunner.RunError.failed(status: 1, message: typed)) {
            try await ScriptMaker.trial(try draft(), input: typed, executable: program.path)
        }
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
        #expect(ScriptMaker.restored(request.messages[1].content[0].text, redaction) == "const a = 'ann@example.com';")
    }

    @Test func aKeyInTheScriptIsHiddenEvenWithRedactionOff() throws {
        let key = "sk-ant-api03-EXAMPLEEXAMPLE1234567890abcdefEXAMPLE"
        var config = Config.default
        config.redaction.enabled = false
        let script = "const key = '\(key)'; const mail = 'ann@example.com';"
        let (request, redaction) = ScriptMaker.request([.init(role: "user", text: script)], config: config)
        let sent = try #require(request.messages.first?.content.first?.text)
        #expect(!sent.contains(key))
        #expect(sent.contains("ann@example.com"))
        #expect(ScriptMaker.restored(sent, redaction) == script)
    }

    @Test func onlyExactPlaceholdersAreRestoredInCode() throws {
        var config = Config.default
        config.redaction.enabled = true
        let (_, redaction) = ScriptMaker.request([.init(role: "user", text: "ann@example.com")], config: config)
        #expect(ScriptMaker.restored("const email_1 = '[EMAIL_1]';", redaction) == "const email_1 = 'ann@example.com';")
    }

    @Test func clippingNeverCutsAHiddenValueInHalf() {
        var settings = RedactionSettings(enabled: true)
        settings.customWords = ["Zorblatt"]
        let start = String(repeating: "x ", count: 245)
        for value in ["ann.smith@example.com", "Zorblatt Zorblatt"] {
            let cut = ScriptPrompt.clipped(start + "abcd " + value + String(repeating: " y", count: 300), hiding: settings)
            #expect(cut.utf16.count <= ScriptPrompt.longestFeedback + 1)
            #expect(!cut.contains("ann.") && !cut.hasSuffix("Zorb…") && !cut.hasSuffix("Zorbl…"))
        }
        let family = String(repeating: "👨‍👩‍👧‍👦", count: 400)
        #expect(ScriptPrompt.clipped(family, hiding: settings).utf16.count <= ScriptPrompt.longestFeedback + 1)
    }
}
