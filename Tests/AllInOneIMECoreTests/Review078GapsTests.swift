import AllInOneIMEQuickJS
import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Review078GapsTests {

    private final class WriteGate: @unchecked Sendable {
        let reached = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0)
        private let armed = Locked(initialState: false)

        func arm() { armed.withLock { $0 = true } }

        func pass() {
            guard armed.withLock({ on in defer { on = false }; return on }) else { return }
            reached.signal()
            _ = release.wait(timeout: .now() + 20)
        }
    }

    private static func store(_ kind: APIKeys.Keychain.Kind) -> APIKeys.Keychain {
        var store = APIKeys.Keychain.inMemory()
        store.kind = kind
        return store
    }

    private static func onThread(_ body: @escaping @Sendable () -> Void) -> DispatchSemaphore {
        let done = DispatchSemaphore(value: 0)
        Thread {
            body()
            done.signal()
        }.start()
        return done
    }

    @Test func keySyncTurnedOffDuringAMoveUploadsNothing() throws {
        let login = Self.store(.legacy), synced = Self.store(.synced), replacedBase = Self.store(.legacy)
        _ = login.write("anthropic", "sk-test-EXAMPLE-0006", "AllInOneIME: Claude", "api.anthropic.com", "0006", nil)
        let gate = WriteGate()
        var replaced = replacedBase
        replaced.write = { account, key, label, comment, ending, saved in
            gate.pass()
            return replacedBase.write(account, key, label, comment, ending, saved)
        }
        let stores = KeySync.Stores(login: login, synced: synced, replaced: replaced, syncing: true)
        gate.arm()

        let readDone = Self.onThread { _ = stores.store.read("anthropic") }
        try #require(gate.reached.wait(timeout: .now() + 10) == .success, "the move never set the key aside")
        stores.turnOff()
        gate.release.signal()
        #expect(readDone.wait(timeout: .now() + 20) == .success)

        #expect(synced.attributes("anthropic") == nil, "uploaded to iCloud Keychain after key sync was turned off")
        #expect(login.read("anthropic") == "sk-test-EXAMPLE-0006", "taken out of the login keychain")
        #expect(!stores.syncing)
    }

    let folder = TestScratch.temporary("review078-gaps-\(UUID().uuidString)")

    @Test func anAICommandsLaterRoundGoesToTheSessionWithItsInstructions() async throws {
        let fake = FakeClaude()
        let session = ClaudeSessionManager(launcher: fake, store: ClaudeSessionStore(directory: folder), userSettings: { nil })
        defer { session.stop() }
        var config = Config.default
        config.provider = .apple
        config.questionBackend = QuestionBackend(.claude)
        let settings = config
        let converter = Converter(loadConfig: { settings }, loadJargon: { _ in [] },
                                  appleModel: StubAppleModel(answer: ["from the provider"]), questionSessions: [.claude: session])
        let round1 = ConversionResult(versions: [CandidateLine("```drafts\nThe rough text, polished.\n```", isComplete: true)])
        let stream = converter.generate(.improve, input: "teh rough text", turns: [Refinement.Turn(answer: round1, instruction: "make it shorter")],
                                        conversation: QuestionConversation())
        let task = Task {
            var last: ConversionUpdate?
            for try await update in stream { last = update }
            return last
        }
        let asked = await Timing.eventually(within: 10) { fake.processes.contains { !$0.messages.isEmpty } }
        let process = try #require(fake.last)
        if asked {
            process.started()
            process.text("```drafts\nShorter.\n```")
            process.done("```drafts\nShorter.\n```")
        }
        _ = try? await task.value
        try #require(asked, "nothing went to the session")
        let message = try #require(process.messages.last)
        let prompt = PresetCommand.improve.defaultPrompt(language: AICommand.promptLanguage)
        #expect(message.contains("<instructions>") && message.contains("</instructions>"), "\(message)")
        #expect(message.contains(prompt), "improve's prompt isn't in the message: \(message)")
        #expect(message.contains("make it shorter"), "\(message)")
    }

    private static func context(seconds: Double) throws -> QuickJSContext {
        let context = try #require(QuickJSEngine(memoryLimit: 16 * 1024 * 1024).makeContext() as? QuickJSContext)
        _ = context.limitTime(to: seconds)
        return context
    }

    private static func nodes(_ value: Any) -> Int {
        if let array = value as? [Any] { return 1 + array.reduce(0) { $0 + nodes($1) } }
        if let dict = value as? [String: Any] { return 1 + dict.values.reduce(0) { $0 + nodes($1) } }
        return 1
    }

    @Test func quickJSStopsAtAPrototypeRing() throws {
        let context = try Self.context(seconds: 5)
        let ring = try #require(context.evaluate(
            "var traps = 0; var p; p = new Proxy({a: 1}, { getPrototypeOf() { traps++; return p; } }); p"))
        let start = Date()
        let dict = ring.toDictionary()
        #expect(Date().timeIntervalSince(start) < 0.5)
        #expect(dict?["a"] as? Int == 1, "\(dict ?? [:])")
        let traps = context.evaluate("traps")?.numberValue
        #expect(traps == 1, "the trap ran \(traps ?? -1) times")
    }

    @Test func quickJSConvertsNothingOnceInterrupted() throws {
        let context = try Self.context(seconds: 5)
        let array = try #require(context.evaluate("var big = []; for (let i = 0; i < 50000; i++) big.push(i); big"))
        let object = try #require(context.evaluate("var wide = {}; for (let i = 0; i < 50000; i++) wide['k' + i] = i; wide"))
        context.interrupt()
        let items = array.toArray()
        let fields = object.toDictionary()
        #expect(items?.isEmpty == true, "\(items?.count ?? -1) items converted after the interrupt")
        #expect(fields?.isEmpty == true, "\(fields?.count ?? -1) fields converted after the interrupt")
    }

    @Test func quickJSToDictionaryKeepsToTheNodeBudget() throws {
        let context = try Self.context(seconds: 5)
        let dag = try #require(context.evaluate("var o = {v: 1}; for (let i = 0; i < 17; i++) o = {l: o, r: o}; o"))
        let (converted, took) = Timing.cpuSeconds { dag.toDictionary() }
        let dict = try #require(converted)
        let count = Self.nodes(dict)
        #expect(count > 1 && count <= 65_537, "converted \(count) nodes")
        #expect(took < 2.0, "took \(took) s of CPU")
    }
}
