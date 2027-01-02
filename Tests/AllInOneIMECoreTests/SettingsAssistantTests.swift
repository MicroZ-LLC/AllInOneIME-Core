import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(MemorySecrets())
struct SettingsAssistantTests {
    final class Model: AppleGuidedBackend, Sendable {
        let availability = AppleModelAvailability.available
        let contextSize = 8192
        let supportedLanguages: Set<String> = ["en", "zh"]
        private let answer: String
        private let asked = Locked<[String]>(initialState: [])

        init(_ answer: String) { self.answer = answer }

        var prompts: [String] { asked.withLock { $0 } }

        func respond(to request: AppleModelRequest) -> AsyncThrowingStream<AppleModelSnapshot, Error> {
            AsyncThrowingStream { $0.finish(throwing: AppleModelError.failed("plain path used")) }
        }

        func respond(to request: AppleModelRequest, schema: GuidedSchema, tools: [GuidedTool]) async throws -> String {
            asked.withLock { $0.append(request.prompt) }
            return answer
        }
    }

    final class Done: Sendable {
        let actions = Locked<[AIConfig.Action]>(initialState: [])
    }

    private static let column = #"{"changes": [{"key": "candidateLayout", "value": "vertical"}]}"#

    private func rig(
        _ members: String = "", answer: String = column, done: Done = Done(),
        facts: @escaping @Sendable (Config, Doctor.Facts) async -> Doctor.Facts = { $1 }
    ) throws -> (SettingsRig, Model) {
        let (rig, model) = (try SettingsRig(members), Model(answer))
        let client = ChatClient(apple: model)
        rig.service.assistant = SettingsAssistant(
            host: SettingsAssistant.Host(
                apps: { AIConfig.AppCatalog() }, packInstalled: { _ in false }, facts: facts,
                perform: { action in done.actions.withLock { $0.append(action) } }),
            service: AIConfigService(client: client), doctor: DoctorService(client: client))
        return (rig, model)
    }

    private func wait(_ until: () -> Bool) async throws {
        for _ in 0..<500 where !until() { try await Task.sleep(for: .milliseconds(10)) }
        #expect(until())
    }

    private func send(_ rig: SettingsRig, _ field: String, _ name: String, _ text: String? = nil, item: String? = nil) async -> SettingsProblem? {
        let action = SettingsAction(field: field, name: name, item: item, value: text.map { .string($0) })
        return SettingsRig.problem(await rig.service.perform(action))
    }

    private func said(_ item: SettingsDocument.Item, _ key: String) -> String? {
        guard case let .object(value)? = item.value else { return nil }
        return value[key]?.string
    }

    @Test func aSentenceBeforeTheFirstSaveIsAppliedToo() async throws {
        let (rig, _) = try rig()
        try FileManager.default.removeItem(at: rig.url)
        #expect(await send(rig, "assistant.ask", "ask", "candidates in a column") == nil)
        try await wait { rig.field("assistant.changes") != nil }
        #expect(await send(rig, "assistant.changes", "apply") == nil)
        #expect(try rig.config().candidateLayout == .vertical)
    }

    @Test func aSentenceIsShownAsChangesBeforeAnythingIsSaved() async throws {
        let (rig, model) = try rig()
        let before = try rig.config().candidateLayout
        #expect(rig.ids.isSuperset(of: ["assistant.ask", "check.run", "check.findings"]) && rig.field("assistant.changes") == nil)
        #expect(await send(rig, "assistant.ask", "ask", "candidates in a column") == nil)
        try await wait { rig.field("assistant.changes") != nil }
        let changes = try #require(rig.field("assistant.changes"))
        #expect(changes.actions == ["apply", "dismiss"] && changes.items?.count == 1)
        #expect(try rig.config().candidateLayout == before && model.prompts.first?.contains("candidates in a column") == true)

        #expect(await send(rig, "assistant.changes", "apply") == nil)
        #expect(try rig.config().candidateLayout == .vertical && rig.field("assistant.changes") == nil)
        #expect(rig.field("assistant.outcome")?.actions == ["undo", "done"])
        #expect(await send(rig, "assistant.outcome", "undo") == nil)
        #expect(try rig.config().candidateLayout == before && rig.field("assistant.outcome")?.actions == ["done"])
        #expect(await send(rig, "assistant.outcome", "done") == nil)
        #expect(rig.field("assistant.outcome") == nil)
    }

    @Test func aChangeMadeMeanwhileIsNotOverwritten() async throws {
        let (rig, _) = try rig()
        #expect(await send(rig, "assistant.ask", "ask", "candidates in a column") == nil)
        try await wait { rig.field("assistant.changes") != nil }
        #expect(rig.set("keyHints", .bool(false)) == nil)
        #expect(await send(rig, "assistant.changes", "apply")?.message == "The settings changed meanwhile: ask again")
        #expect(try rig.config().candidateLayout == Config.default.candidateLayout && rig.field("assistant.changes") == nil)
    }

    @Test func aKeyTypedThereIsNotSent() async throws {
        let (rig, model) = try rig()
        let key = "sk-ant-api03-EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE"
        #expect(await send(rig, "assistant.ask", "ask", key) != nil && model.prompts.isEmpty)
        #expect(await send(rig, "assistant.ask", "ask", "use Claude with \(key)") == nil)
        try await wait { rig.field("assistant.changes") != nil }
        #expect(model.prompts.count == 1 && model.prompts.allSatisfy { !$0.contains("sk-ant") })
        #expect(rig.field("assistant.changes")?.status?.contains("wasn't sent") == true)
    }

    @Test(arguments: [true, false])
    func nothingIsAskedOfAnAIWhileTheSettingsCannotBeRead(_ isFile: Bool) async throws {
        let (rig, model) = try rig()
        if isFile { try Data("{ not json".utf8).write(to: rig.url) } else {
            try? FileManager.default.removeItem(at: rig.url)
            try FileManager.default.createDirectory(at: rig.url, withIntermediateDirectories: false)
        }
        #expect(await send(rig, "check.run", "check.run", "nothing happens as I type") == nil)
        try await wait { rig.field("check.run")?.status?.hasPrefix("Couldn't ask the AI: ") == true }
        #expect(model.prompts.isEmpty && rig.field("check.findings")?.items?.isEmpty == false)
    }

    @Test func iCloudSyncIsRefusedWhereThereIsNone() async throws {
        let (rig, _) = try rig(answer: #"{"changes": [{"key": "iCloudSync", "value": true}]}"#)
        #expect(await send(rig, "assistant.ask", "ask", "sync with iCloud") == nil)
        try await wait { rig.field("assistant.ask")?.running != true }
        #expect(rig.field("assistant.changes")?.actions != ["apply", "dismiss"])
    }

    @Test func aMissingPackIsFoundAndDownloaded() async throws {
        let done = Done()
        let (rig, _) = try rig(#""inputLanguages": ["en", "zh"]"#, done: done) { _, facts in
            var facts = facts
            facts.packs = [.chinese: .missing]
            return facts
        }
        #expect(await send(rig, "check.findings", "probe") == nil)
        try await wait { rig.field("check.findings")?.items?.isEmpty == false }
        let items = try #require(rig.field("check.findings")?.items)
        let pack = try #require(items.first { $0.actions == ["fix.downloadPack"] })
        #expect(said(pack, "area") == "languagePacks" && said(pack, "status") == "problem")
        #expect(items.last?.id == "fine" && items.last?.fields?.isEmpty == false)
        #expect(await send(rig, "check.findings", "fix.downloadPack", item: pack.id) == nil)
        #expect(done.actions.withLock { $0 } == [.downloadPack(.chinese)])
    }

    @Test func aFixIsTheShownOneAfterTheResultsChanged() async throws {
        let (done, missing) = (Done(), Locked<[Language]>(initialState: [.korean]))
        let (rig, _) = try rig(#""inputLanguages": ["en", "zh", "ko"]"#, done: done) { _, facts in
            var facts = facts
            facts.packs = [.chinese: .installed, .korean: .installed]
            for language in missing.withLock({ $0 }) { facts.packs[language] = .missing }
            return facts
        }
        func packs() -> [SettingsDocument.Item] {
            rig.field("check.findings")?.items?.filter { $0.actions == ["fix.downloadPack"] } ?? []
        }
        #expect(await send(rig, "check.run", "check.run") == nil)
        try await wait { packs().count == 1 }
        let shown = try #require(packs().first?.id)
        missing.withLock { $0 = [.chinese, .korean] }
        #expect(await send(rig, "check.run", "check.run") == nil)
        try await wait { packs().count == 2 }
        #expect(Set(packs().map(\.id)).count == 2 && packs().last?.id == shown)
        #expect(await send(rig, "check.findings", "fix.openPrivacy", item: shown) != nil, "it does not offer that")
        #expect(await send(rig, "check.findings", "fix.downloadPack", item: shown) == nil)
        #expect(done.actions.withLock { $0 } == [.downloadPack(.korean)], "what was clicked, not what took its row")
    }

    @Test func aBrokenConfigIsStillChecked() async throws {
        let (rig, _) = try rig()
        try Data("{ broken".utf8).write(to: rig.url)
        #expect(await send(rig, "check.findings", "probe") == nil)
        try await wait {
            rig.field("check.findings")?.items?.contains { said($0, "area") == "config" } == true
        }
        #expect(await send(rig, "assistant.ask", "ask", "candidates in a column") != nil, "nothing is changed in a file that can't be read")
    }

    @Test(arguments: ["undo", "done", "ask"])
    func aConnectionTestThatEndsLateSaysNothingOfWhatCameAfter(_ next: String) async throws {
        let (rig, _) = try rig(answer: #"{"changes": [{"key": "provider", "value": "gemini"}]}"#)
        let (tested, (late, go)) = (Locked(initialState: 0), AsyncStream.makeStream(of: Void.self))
        rig.service.assistant?.attach(
            SettingsAssistant.Access(
                url: rig.url, keySource: { _ in .keychain },
                test: { _ in
                    tested.withLock { $0 += 1 }
                    for await _ in late { break }
                    tested.withLock { $0 += 1 }
                    return .passed("first")
                }, changed: {}))
        #expect(await send(rig, "assistant.ask", "ask", "use Gemini") == nil)
        try await wait { rig.field("assistant.changes") != nil }
        #expect(rig.field("assistant.changes")?.items?.map(\.detail) == ["Amazon Bedrock → Gemini API"])
        #expect(await send(rig, "assistant.changes", "apply") == nil)
        try await wait { tested.withLock { $0 } == 1 }
        #expect(rig.field("assistant.outcome")?.status == "Testing the connection…")
        if next == "ask" {
            #expect(await send(rig, "assistant.ask", "ask", "use Gemini") == nil)
        } else {
            #expect(await send(rig, "assistant.outcome", next) == nil)
        }
        go.yield()
        try await wait { tested.withLock { $0 } == 2 }
        try await Task.sleep(for: .milliseconds(100))
        #expect(rig.service.assistant?.shown.connection == nil)
    }

    @Test func aCheckThatWasStoppedSaysNothingOfTheNewerOne() async throws {
        let (rig, _) = try rig(#""provider": "gemini""#)
        let (begun, (late, go)) = (Locked(initialState: 0), AsyncStream.makeStream(of: Void.self)), ended = Locked(initialState: false)
        rig.service.assistant?.attach(
            SettingsAssistant.Access(
                url: rig.url, keySource: { _ in .keychain },
                test: { _ in
                    let number = begun.withLock { $0 += 1; return $0 }
                    guard number == 1 else { return .failed("the newer one") }
                    for await _ in late { break }
                    ended.withLock { $0 = true }
                    return .failed("the stopped one")
                }, changed: {}))
        func says(_ words: String) -> Bool {
            rig.field("check.findings")?.items?.contains { "\($0)".contains(words) } == true
        }
        #expect(await send(rig, "check.run", "check.run", "") == nil)
        try await wait { begun.withLock { $0 } == 1 }
        #expect(await send(rig, "check.run", "cancel") == nil)
        #expect(await send(rig, "check.run", "check.run", "") == nil)
        try await wait { says("the newer one") }
        go.yield()
        try await wait { ended.withLock { $0 } }
        try await Task.sleep(for: .milliseconds(100))
        #expect(await send(rig, "check.findings", "probe") == nil)
        try await Task.sleep(for: .milliseconds(200))
        #expect(says("the newer one") && !says("the stopped one"))
    }

    #if !os(Windows)
    @Test func aRepairThatCannotBeSavedSaysSoAndStaysOffered() async throws {
        let (rig, _) = try rig(#""outputLanguages": ["en", "ja", "en"]"#)
        #expect(await send(rig, "check.findings", "probe") == nil)
        try await wait { rig.field("check.findings")?.items?.contains { $0.actions == ["fix.repairConfig"] } == true }
        let item = try #require(rig.field("check.findings")?.items?.first { $0.actions == ["fix.repairConfig"] })
        #expect(await send(rig, "check.findings", "fix.repairConfig", item: item.id) == nil)
        try await wait { rig.field("assistant.changes")?.actions == ["apply", "dismiss"] }

        let (before, folder) = (try Data(contentsOf: rig.url), rig.url.deletingLastPathComponent().path)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
        let problem = await send(rig, "assistant.changes", "apply")
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder)
        #expect(problem?.message.hasPrefix("Not saved: ") == true)
        #expect(try Data(contentsOf: rig.url) == before && rig.field("assistant.outcome") == nil)
        #expect(await send(rig, "assistant.changes", "apply") == nil)
        #expect(try String(contentsOf: rig.url, encoding: .utf8).components(separatedBy: #""en""#).count == 3)
    }
    #endif
}
