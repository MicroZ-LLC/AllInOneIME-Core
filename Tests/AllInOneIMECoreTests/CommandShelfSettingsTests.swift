import AllInOneIMETestSupport
import CryptoKit
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore

final class ShelfIndexStub: URLProtocol, @unchecked Sendable {
    static let files = Locked<[String: Data]>(initialState: [:])

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let body = Self.files.withLock({ $0[url.absoluteString] }),
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [:]) else {
            client?.urlProtocol(self, didFailWithError: URLError(.fileDoesNotExist))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    static func library(_ entries: String, in directory: URL) throws -> PluginLibrary {
        let base = "https://shelf-\(UUID().uuidString.lowercased()).test/lib/", key = Curve25519.Signing.PrivateKey()
        let index = Data(#"{"schema": 1, "plugins": [\#(entries)]}"#.utf8)
        let signature = try key.signature(for: index).base64EncodedString()
        files.withLock { ($0[base + "index.json"], $0[base + "index.json.sig"]) = (index, Data(signature.utf8)) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ShelfIndexStub.self]
        return PluginLibrary(baseURL: try #require(URL(string: base)), publicKey: key.publicKey.rawRepresentation,
                             session: URLSession(configuration: configuration), directory: directory)
    }
}

@Suite(.serialized, MemorySecrets())
struct CommandShelfSettingsTests {
    typealias JSON = AIConfig.JSONValue

    struct Tried: Equatable {
        var item: String
        var typed: String
        var commands: [String]
        var plugins: [String]
        var entries: [String]?
    }

    final class Shelf: Sendable {
        let drawn = Locked<CommandShelfSettings.Contents?>(initialState: nil)
        let tried = Locked<[Tried]>(initialState: [])

        func settings(platforms: [SettingsPlatform]? = nil, onField: [String]? = nil,
                      outcome: Result<String, PluginStage.Failure> = .success("391")) -> CommandShelfSettings {
            CommandShelfSettings(draw: { contents in
                self.drawn.withLock { $0 = contents }
                var field = SettingsDocument.Field(id: CommandShelfSettings.field, kind: .items, label: "Commands", value: .string("page"))
                (field.platforms, field.actions) = (platforms, onField)
                field.items = [SettingsDocument.Item(id: "plugin:calc", title: "calc", actions: [SettingsAction.test]),
                               SettingsDocument.Item(id: "own:sig", title: "sig")]
                return field
            }, tryOut: { item, typed, contents in
                self.tried.withLock {
                    $0.append(Tried(item: item, typed: typed, commands: contents.config.customCommands.map(\.name),
                                    plugins: contents.plugins.map(\.name), entries: contents.entries?.map(\.name)))
                }
                return outcome
            })
        }
    }

    static let config = #"{"provider": "anthropic", "customCommands": [{"name": "sig", "type": "snippet", "text": "Best"}]}"#

    func service(platform: SettingsPlatform = .windows, library: PluginLibrary? = nil) throws -> (SettingsService, URL) {
        let folder = TestScratch.temporary("command-shelf-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("config.json")
        try Data(Self.config.utf8).write(to: url)
        let library = library ?? PluginLibrary(directory: folder.appendingPathComponent("plugins", isDirectory: true))
        return (SettingsService(store: SettingsStore(configURL: url), platform: platform, library: library), folder)
    }

    func problem(_ result: Result<SettingsActionOutcome, SettingsProblem>) -> SettingsProblem? {
        if case let .failure(problem) = result { return problem }
        return nil
    }

    func fields(_ document: SettingsDocument, _ section: String) -> [String] {
        document.sections.filter { $0.id == section }.flatMap { $0.fields.map(\.id) }
    }

    @Test func withoutTheHookTheDocumentIsAsItWas() async throws {
        let (service, folder) = try service()
        defer { try? FileManager.default.removeItem(at: folder) }
        let before = service.document()
        #expect(before.field(CommandShelfSettings.field) == nil && fields(before, "commands") == ["commands.custom"])
        let action = SettingsAction(field: CommandShelfSettings.field, name: SettingsAction.test, item: "plugin:calc", value: .string("1"))
        var unknown = action
        unknown.field = "no.such.setting"
        var refused = try #require(problem(await service.perform(unknown)))
        #expect(refused.code == .unknownField)
        refused.field = action.field
        #expect(problem(await service.perform(action)) == refused)

        service.commandShelf = Shelf().settings()
        var with = service.document()
        #expect(with != before)
        for index in with.sections.indices { with.sections[index].fields.removeAll { $0.id == CommandShelfSettings.field } }
        #expect(with == before)
        service.commandShelf = nil
        #expect(service.document() == before)
    }

    @Test(arguments: [(nil, true), ([.windows], true), ([.mac, .windows], true), ([.mac], false), ([], false)] as [([SettingsPlatform]?, Bool)])
    func theDrawnFieldIsTheCommandsLastWhereItsPlatformIs(platforms: [SettingsPlatform]?, shown: Bool) async throws {
        let (service, folder) = try service()
        defer { try? FileManager.default.removeItem(at: folder) }
        let shelf = Shelf()
        service.commandShelf = shelf.settings(platforms: platforms)
        let document = service.document()
        #expect(fields(document, "commands") == ["commands.custom"] + (shown ? [CommandShelfSettings.field] : []))
        #expect(document.sections.flatMap { $0.fields }.filter { $0.id == CommandShelfSettings.field }.count == (shown ? 1 : 0))
        if shown {
            let field = try #require(document.field(CommandShelfSettings.field))
            #expect(field.kind == .items && field.value == .string("page") && field.items?.map(\.id) == ["plugin:calc", "own:sig"])
        }
        let action = SettingsAction(field: CommandShelfSettings.field, name: SettingsAction.test, item: "plugin:calc", value: .string("1"))
        #expect(problem(await service.perform(action))?.code == (shown ? nil : .unknownField))
        #expect(shelf.tried.withLock { $0.count } == (shown ? 1 : 0))
    }

    @Test func theFieldFollowsTheServicesPlatform() throws {
        let (mac, folder) = try service(platform: .mac)
        defer { try? FileManager.default.removeItem(at: folder) }
        for (platforms, shown) in [([.windows], false), ([.mac], true)] as [([SettingsPlatform], Bool)] {
            mac.commandShelf = Shelf().settings(platforms: platforms)
            #expect((mac.document().field(CommandShelfSettings.field) != nil) == shown)
        }
    }

    @Test func theDrawingGetsThePluginsTheLibraryAndTheConfig() async throws {
        let plugins = TestScratch.temporary("command-shelf-plugins-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: plugins) }
        func entry(_ name: String, _ version: String) -> String {
            #"{"name": "\#(name)", "version": "\#(version)", "type": "script", "base": "p/", "files": {}}"#
        }
        let index = [entry("stock", "1.1.0"), entry("mine", "1.0.0"), entry("xe", "1.0.0")].joined(separator: ", ")
        let (service, folder) = try service(library: ShelfIndexStub.library(index, in: plugins))
        defer { try? FileManager.default.removeItem(at: folder) }
        func manifest(_ name: String) -> String { #"{"name": "\#(name)", "version": "1.0.0", "type": "script", "script": "main.js"}"# }
        for (name, file, text) in [("mine", "plugin.json", manifest("mine")), ("stock", "plugin.json", manifest("stock")),
                                   ("stock", "install.json", #"{"version": "1.0.0", "files": {}, "source": "registry"}"#),
                                   ("broken", "plugin.json", "{ not json")] {
            let plugin = plugins.appendingPathComponent(name, isDirectory: true)
            try FileManager.default.createDirectory(at: plugin, withIntermediateDirectories: true)
            try Data(text.utf8).write(to: plugin.appendingPathComponent(file))
        }
        let shelf = Shelf()
        service.commandShelf = shelf.settings()

        _ = service.document()
        let before = try #require(shelf.drawn.withLock { $0 })
        #expect(before.config.customCommands.map(\.name) == ["sig"])
        #expect(before.plugins.map(\.name) == ["mine", "stock"] && before.plugins.map(\.isLocal) == [true, false])
        #expect(before.skipped.map(\.folder) == ["broken"] && before.skipped.allSatisfy { !$0.reason.isEmpty })
        #expect(before.entries == nil && before.status.isEmpty)

        #expect(problem(await service.perform(SettingsAction(field: "plugins.library", name: SettingsAction.browse))) == nil)
        _ = service.document()
        let after = try #require(shelf.drawn.withLock { $0 })
        #expect(after.entries?.map(\.name).sorted() == ["mine", "stock", "xe"])
        #expect(after.status == ["stock": .update(from: "1.0.0"), "mine": .local, "xe": .notInstalled])

        let action = SettingsAction(field: CommandShelfSettings.field, name: SettingsAction.test, item: "plugin:stock", value: .string("AAPL"))
        #expect(problem(await service.perform(action)) == nil)
        let tried = try #require(shelf.tried.withLock { $0.first })
        #expect(tried.item == "plugin:stock" && tried.typed == "AAPL" && tried.commands == ["sig"] && tried.plugins == ["mine", "stock"])
        #expect(tried.entries?.sorted() == ["mine", "stock", "xe"])
    }

    @Test(arguments: [.success("391"), .failure(.init(message: "No result"))] as [Result<String, PluginStage.Failure>])
    func aTrialAnswersWhatTryOutGives(outcome: Result<String, PluginStage.Failure>) async throws {
        let (service, folder) = try service()
        defer { try? FileManager.default.removeItem(at: folder) }
        let shelf = Shelf()
        service.commandShelf = shelf.settings(outcome: outcome)
        let action = SettingsAction(field: CommandShelfSettings.field, name: SettingsAction.test, item: "plugin:calc", value: .string(" 23 * 17 "))
        let answer = await service.perform(action)
        switch outcome {
        case let .success(text): #expect(answer == .success(SettingsActionOutcome(message: text)))
        case let .failure(failure):
            #expect(answer == .failure(SettingsProblem(.failed, field: CommandShelfSettings.field, message: failure.message)))
        }
        #expect(shelf.tried.withLock { $0 } == [Tried(item: "plugin:calc", typed: " 23 * 17 ", commands: ["sig"], plugins: [], entries: nil)])
    }

    @Test(arguments: [(nil, .string("1")), ("plugin:calc", nil), ("plugin:calc", .null), ("plugin:calc", .number(1)),
                      ("plugin:calc", .object(["sample": .string("1")]))] as [(String?, JSON?)])
    func aTrialNeedsAnItemAndAText(item: String?, value: JSON?) async throws {
        let (service, folder) = try service()
        defer { try? FileManager.default.removeItem(at: folder) }
        let shelf = Shelf()
        service.commandShelf = shelf.settings(onField: [SettingsAction.test])
        let action = SettingsAction(field: CommandShelfSettings.field, name: SettingsAction.test, item: item, value: value)
        let refused = try #require(problem(await service.perform(action)))
        #expect(refused.code == .badValue && refused.field == CommandShelfSettings.field && !refused.message.isEmpty)
        #expect(shelf.tried.withLock { $0.isEmpty })
    }

    @Test func theOtherActionsGoTheirOwnWay() async throws {
        let (service, folder) = try service()
        defer { try? FileManager.default.removeItem(at: folder) }
        let shelf = Shelf()
        service.commandShelf = shelf.settings()
        let command: JSON = .object(["name": .string("bye"), "type": .string("snippet"), "text": .string("Goodbye")])
        #expect(problem(await service.perform(SettingsAction(field: "commands.custom", name: SettingsAction.save, value: command))) == nil)
        #expect(service.document().field("commands.custom")?.items?.map(\.id) == ["sig", "bye"])
        #expect(problem(service.performNow(SettingsAction(field: "commands.custom", name: SettingsAction.delete, item: "sig"))) == nil)
        #expect(service.document().field("commands.custom")?.items?.map(\.id) == ["bye"])
        #expect(shelf.drawn.withLock { $0?.config.customCommands.map(\.name) } == ["bye"])
        for name in [SettingsAction.install, SettingsAction.save, SettingsAction.delete] {
            let action = SettingsAction(field: CommandShelfSettings.field, name: name, item: "plugin:calc", value: .string("1"))
            #expect(problem(await service.perform(action))?.code == .notChangeable, "\(name)")
        }
        #expect(shelf.tried.withLock { $0.isEmpty })
    }

    enum Ending: CaseIterable { case sameAgain, anotherItem, cancel, cancelItem, callerCancelled }

    final class Trials: Sendable {
        let started = Locked<[String]>(initialState: [])
        let stopped = Locked<[String]>(initialState: [])
        let released = Locked<Set<String>>(initialState: [])

        func settings() -> CommandShelfSettings {
            CommandShelfSettings(draw: { contents in
                var field = SettingsDocument.Field(id: CommandShelfSettings.field, kind: .items, label: "Commands")
                field.items = contents.config.customCommands.map { SettingsDocument.Item(id: "own:" + $0.name, title: $0.name) }
                field.items?.append(SettingsDocument.Item(id: "plugin:calc", title: "calc", actions: [SettingsAction.test]))
                return field
            }, tryOut: { _, typed, _ in
                self.started.withLock { $0.append(typed) }
                var stopped = false
                while !self.released.withLock({ $0.contains(typed) }) {
                    if !stopped, Task.isCancelled {
                        stopped = true
                        self.stopped.withLock { $0.append(typed) }
                    }
                    await Task.detached { try? await Task.sleep(nanoseconds: 2_000_000) }.value
                }
                return .success("answer to " + typed)
            })
        }

        func release(_ typed: String) { released.withLock { _ = $0.insert(typed) } }

        static func eventually(_ happened: () -> Bool) async -> Bool {
            for _ in 0..<2000 where !happened() { try? await Task.sleep(nanoseconds: 5_000_000) }
            return happened()
        }
    }

    func trial(_ typed: String, item: String = "plugin:calc") -> SettingsAction {
        SettingsAction(field: CommandShelfSettings.field, name: SettingsAction.test, item: item, value: .string(typed))
    }

    @Test(arguments: Ending.allCases)
    func aTrialEndsWhenAnotherStartsOrItIsCancelled(ending: Ending) async throws {
        let (service, folder) = try service()
        defer { try? FileManager.default.removeItem(at: folder) }
        let trials = Trials()
        service.commandShelf = trials.settings()
        let first = Task { await service.perform(trial("first")) }
        #expect(await Trials.eventually { trials.started.withLock { $0 == ["first"] } })
        var later: Task<Result<SettingsActionOutcome, SettingsProblem>, Never>?
        switch ending {
        case .sameAgain: later = Task { await service.perform(trial("second")) }
        case .anotherItem: later = Task { await service.perform(trial("second", item: "plugin:other")) }
        case .cancel, .cancelItem:
            let cancel = SettingsAction(field: CommandShelfSettings.field, name: SettingsAction.cancel, item: ending == .cancel ? nil : "plugin:calc")
            #expect(problem(service.performNow(cancel)) == nil)
        case .callerCancelled: first.cancel()
        }
        let ended = try #require(problem(await first.value))
        #expect(ended.code == .cancelled && ended.field == CommandShelfSettings.field && !ended.message.isEmpty)
        #expect(await Trials.eventually { trials.stopped.withLock { $0 == ["first"] } })
        let next = later ?? Task { await service.perform(trial("second")) }
        #expect(await Trials.eventually { trials.started.withLock { $0 == ["first", "second"] } })
        trials.release("first")
        try await Task.sleep(nanoseconds: 50_000_000)
        #expect(trials.stopped.withLock { $0 } == ["first"])
        trials.release("second")
        #expect(await next.value == .success(SettingsActionOutcome(message: "answer to second")))
    }

    @Test func aTrialLeavesTheDocumentAlone() async throws {
        let (service, folder) = try service()
        defer { try? FileManager.default.removeItem(at: folder) }
        let trials = Trials()
        service.commandShelf = trials.settings()
        let before = service.current()
        let run = Task { await service.perform(trial("first")) }
        #expect(await Trials.eventually { trials.started.withLock { $0 == ["first"] } })
        #expect(service.current() == before)
        trials.release("first")
        #expect(problem(await run.value) == nil)
        #expect(service.current() == before)
        let again = Task { await service.perform(trial("second")) }
        #expect(await Trials.eventually { trials.started.withLock { $0.count == 2 } })
        #expect(problem(service.performNow(SettingsAction(field: CommandShelfSettings.field, name: SettingsAction.cancel))) == nil)
        #expect(problem(await again.value)?.code == .cancelled)
        #expect(service.document() == before.document)
    }
}
