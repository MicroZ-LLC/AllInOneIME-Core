import AllInOneIMETestSupport
import CryptoKit
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore

@Suite("Hosted routes: where the list comes from")
struct HostedRoutesFetchAcceptanceTests {
    static let main = HostedRoutesRig.main, japan = HostedRoutesRig.japan, third = HostedRoutesRig.third
    static let builtIn = [main, japan]
    static let published = [japan, third]
    static let minute: TimeInterval = 60, hour: TimeInterval = 3600, day: TimeInterval = 24 * 3600
    static let address = "https://allinoneime.com/cloud-routes.json"

    static func file() -> URL { TestScratch.temporary("hosted-routes-\(UUID().uuidString)/cloud-routes.json") }

    enum Failure: String, CaseIterable, Sendable {
        case offline, notFound, serverError, malformed, schemaTwo, tooLong, emptyList, noSignature, anothersSignature, signatureOfAnotherList

        func publication(by publisher: HostedRoutesPublisher) throws -> HostedRoutesPublisher.Publication {
            let list = try HostedRoutesPublisher.json([HostedRoutesFetchAcceptanceTests.main])
            switch self {
            case .offline: return .fails(.notConnectedToInternet)
            case .notFound: return .status(404)
            case .serverError: return .status(500)
            case .malformed: return try publisher.signed(Data("{".utf8))
            case .schemaTwo: return try publisher.signed(Data(#"{"schema":2,"routes":["https://jp.allinoneime.com"]}"#.utf8))
            case .tooLong: return try publisher.signed(list + Data(repeating: UInt8(ascii: " "), count: 16385 - list.count))
            case .emptyList: return try publisher.signed(Data(#"{"schema":1,"routes":[]}"#.utf8))
            case .noSignature: return .files(list: list, signature: Data())
            case .anothersSignature:
                return .files(list: list, signature: Data(try Curve25519.Signing.PrivateKey().signature(for: list).base64EncodedString().utf8))
            case .signatureOfAnotherList:
                return .files(list: list, signature: Data(try publisher.key.signature(for: Data("{}".utf8)).base64EncodedString().utf8))
            }
        }
    }

    static func publisher(_ publication: HostedRoutesPublisher.Publication = .list(published)) -> HostedRoutesPublisher {
        HostedRoutesPublisher(clock: HostedRoutesClock(), publication)
    }

    @Test func theListAndItsSignatureAreAskedForWithNothingAboutTheUser() async throws {
        let rig = await HostedRoutesRig([Self.main])
        let asked = rig.publisher.asked.map(\.request)
        #expect(asked.map { $0.url?.absoluteString } == [Self.address, Self.address + ".sig"])
        for request in asked {
            #expect(request.httpMethod == "GET")
            #expect(request.httpBody == nil && request.httpBodyStream == nil)
            #expect(!request.httpShouldHandleCookies)
            let headers = request.allHTTPHeaderFields ?? [:]
            #expect(Set(headers.keys.map { $0.lowercased() }).isSubset(of: ["user-agent", "accept-language", "accept"]), "\(headers)")
            #expect(headers["User-Agent"]?.contains(where: \.isNumber) == false, "\(headers)")
            #expect(headers["Accept-Language"] != nil)
        }
    }

    @Test func aRequestNeverWaitsForTheList() async throws {
        let clock = HostedRoutesClock()
        let network = HostedRoutesNetwork(clock: clock), publisher = HostedRoutesPublisher(clock: clock, .hangs)
        let rig = await HostedRoutesRig()
        network.reply(Self.main, .says("from the built-in route"))
        network.reply(Self.japan, .says("from Japan"))
        let client = rig.client(HostedRoutesRig.routing(network, publisher.list()))
        func chat() -> HostedRoutesCall<Void> {
            HostedRoutesCall(clock: clock) { [stream = rig.stream(client: client)] call in
                for try await event in stream { if case let .textDelta(text) = event { call.heard(text) } }
            }
        }
        let first = chat()
        await clock.advance(to: 0.1)
        #expect(network.sent.map(\.host) == [HostedService.host])
        publisher.release(as: .list([Self.japan, Self.main]))
        await clock.advance(to: 1)
        #expect(first.text == "from the built-in route" && first.error == nil)
        #expect(network.sent.map(\.at) == [0])
        #expect(await Timing.eventually { publisher.asked.count == 2 })
        await clock.advance(to: 2)
        let second = chat()
        await clock.advance(to: 3)
        #expect(second.text == "from Japan")
        #expect(network.sent.map(\.at) == [0, 2])
        #expect(publisher.listsAskedAt == [0])
    }

    @Test func aGoodListIsReadAgainAfterSixHours() async {
        let publisher = Self.publisher(), list = publisher.list()
        for time in [0, 1, 6 * Self.hour - 60, 6 * Self.hour] {
            await publisher.clock.advance(to: time)
            await list.refreshIfDue()?.value
        }
        #expect(publisher.listsAskedAt == [0, 6 * Self.hour])
        #expect(list.current.origins == Self.published)
    }

    @Test func aFailureIsTriedAgainAfterFifteenMinutes() async {
        let publisher = Self.publisher(.fails(.timedOut)), list = publisher.list()
        for time in [0, 1, 15 * Self.minute - 1, 15 * Self.minute] {
            await publisher.clock.advance(to: time)
            await list.refreshIfDue()?.value
        }
        #expect(publisher.listsAskedAt == [0, 15 * Self.minute])
        #expect(list.current.origins == Self.builtIn)
    }

    @Test func manyCallsAtOnceReadItOnce() async {
        let publisher = Self.publisher(.hangs), list = publisher.list()
        let reads = await withTaskGroup(of: Task<Void, Never>?.self) { group in
            for _ in 0..<20 { group.addTask { list.refreshIfDue() } }
            return await group.reduce(into: [Task<Void, Never>]()) { tasks, task in if let task { tasks.append(task) } }
        }
        #expect(reads.count == 1)
        #expect(await Timing.eventually { publisher.asked.count == 1 })
        publisher.release(as: .list(Self.published))
        for read in reads { await read.value }
        #expect(publisher.listsAskedAt == [0])
        #expect(list.current.origins == Self.published)
    }

    @Test(arguments: [true, false])
    func aRestartDoesNotAskAgain(succeeded: Bool) async {
        let file = Self.file()
        let publisher = Self.publisher(succeeded ? .list(Self.published) : .status(500))
        await publisher.list(file: file).refreshIfDue()?.value
        await publisher.clock.advance(to: succeeded ? Self.hour : 5 * Self.minute)
        let restarted = publisher.list(file: file)
        await restarted.refreshIfDue()?.value
        #expect(publisher.listsAskedAt == [0])
        #expect(restarted.current.origins == (succeeded ? Self.published : Self.builtIn))
        await publisher.clock.advance(to: succeeded ? 6 * Self.hour : 15 * Self.minute)
        await restarted.refreshIfDue()?.value
        #expect(publisher.listsAskedAt.count == 2)
    }

    @Test func theCacheIsOnePrivateFile() async throws {
        let file = Self.file(), publisher = Self.publisher()
        await publisher.list(file: file).refreshIfDue()?.value
        #expect(try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path) == [file.lastPathComponent])
        #if !os(Windows)
        let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber
        #expect(mode?.intValue == 0o600)
        #endif
    }

    @Test(arguments: ["", "{", "{}", "[]", "not JSON"])
    func aBrokenCacheIsNoCache(content: String) async throws {
        let file = Self.file(), publisher = Self.publisher()
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(content.utf8).write(to: file)
        let list = publisher.list(file: file)
        #expect(list.current.origins == Self.builtIn)
        await list.refreshIfDue()?.value
        #expect(list.current.origins == Self.published)
        #expect(publisher.list(file: file).current.origins == Self.published)
    }

    @Test func aFolderThatCannotBeWrittenLeavesTheListInMemory() async throws {
        let blocker = TestScratch.temporary("hosted-routes-\(UUID().uuidString)"), publisher = Self.publisher()
        try Data("a file".utf8).write(to: blocker)
        let list = publisher.list(file: blocker.appendingPathComponent("folder/cloud-routes.json"))
        #expect(list.current.origins == Self.builtIn)
        await list.refreshIfDue()?.value
        #expect(list.current.origins == Self.published)
        #expect(await list.refreshIfDue()?.value == nil)
    }

    static func edited(_ value: Any, _ old: Data, _ new: Data) -> (value: Any, changes: Int) {
        if let text = value as? String {
            return Data(base64Encoded: text) == old ? (new.base64EncodedString(), 1) : (text, 0)
        }
        if let list = value as? [Any] {
            let parts = list.map { edited($0, old, new) }
            return (parts.map(\.value), parts.map(\.changes).reduce(0, +))
        }
        if let object = value as? [String: Any] {
            let parts = object.mapValues { edited($0, old, new) }
            return (parts.mapValues(\.value), parts.values.map(\.changes).reduce(0, +))
        }
        return (value, 0)
    }

    @Test(arguments: [["https://evil.com"], [HostedRoutesRig.third], [HostedRoutesRig.main]])
    func aCacheEditedByHandIsNotTrusted(origins: [String]) async throws {
        let file = Self.file(), publisher = Self.publisher()
        await publisher.list(file: file).refreshIfDue()?.value
        #expect(publisher.list(file: file).current.origins == Self.published)
        let kept = try JSONSerialization.jsonObject(with: Data(contentsOf: file))
        let edit = Self.edited(kept, try HostedRoutesPublisher.json(Self.published), try HostedRoutesPublisher.json(origins))
        try #require(edit.changes == 1, "the signed bytes are in the cache as they were read")
        try JSONSerialization.data(withJSONObject: edit.value).write(to: file)
        #expect(publisher.list(file: file).current.origins == Self.builtIn)
    }

    @Test func aCacheSignedByAnotherKeyIsNotTrusted() async {
        let file = Self.file(), publisher = Self.publisher()
        await publisher.list(file: file).refreshIfDue()?.value
        let other = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation
        #expect(publisher.list(file: file, publicKey: other).current.origins == Self.builtIn)
    }

    @Test(arguments: [false, true])
    func aCachedListIsUsedForSevenDays(restarting: Bool) async {
        let file = Self.file(), publisher = Self.publisher(), first = publisher.list(file: file)
        await first.refreshIfDue()?.value
        publisher.publish(.fails(.timedOut))
        for time in [Self.day, 3 * Self.day, 7 * Self.day - 1] {
            await publisher.clock.advance(to: time)
            let list = restarting ? publisher.list(file: file) : first
            await list.refreshIfDue()?.value
            #expect(list.current.origins == Self.published, "at \(time)")
        }
        await publisher.clock.advance(to: 7 * Self.day)
        #expect((restarting ? publisher.list(file: file) : first).current.origins == Self.builtIn)
    }

    @Test(arguments: [false, true])
    func aDateInTheFutureIsDueAndNeverLastsLonger(restarting: Bool) async {
        let file = Self.file(), ahead = Self.publisher()
        await ahead.clock.advance(to: Self.day)
        let early = ahead.list(file: file)
        await early.refreshIfDue()?.value
        let clock = HostedRoutesClock(), asked = Locked(initialState: 0)
        func reopened() -> HostedRouteList {
            HostedRouteList(
                file: file, publicKey: ahead.key.publicKey.rawRepresentation, today: { HostedRoutesPublisher.date(clock.now) },
                fetch: { _ in
                    asked.withLock { $0 += 1 }
                    throw URLError(.timedOut)
                })
        }
        let list = reopened()
        await list.refreshIfDue()?.value
        #expect(asked.withLock { $0 } == 1)
        #expect(list.current.origins == Self.published)
        await clock.advance(to: 7 * Self.day)
        #expect((restarting ? reopened() : list).current.origins == Self.builtIn)
    }

    @Test(arguments: Failure.allCases, [true, false])
    func aFailureKeepsWhatThereWas(failure: Failure, hadList: Bool) async throws {
        let publisher = Self.publisher(), list = publisher.list(file: Self.file())
        if hadList { await list.refreshIfDue()?.value }
        let known = hadList ? Self.published : Self.builtIn, due = hadList ? 6 * Self.hour : 0
        publisher.publish(try failure.publication(by: publisher))
        for time in [due, due + 15 * Self.minute - 1, due + 15 * Self.minute] {
            await publisher.clock.advance(to: time)
            await list.refreshIfDue()?.value
            #expect(list.current.origins == known)
        }
        #expect(publisher.listsAskedAt == (hadList ? [0] : []) + [due, due + 15 * Self.minute])
        await publisher.clock.advance(to: 7 * Self.day)
        #expect(list.current.origins == Self.builtIn)
    }

    @Test func anEndlessListIsLeftAtItsLimit() async throws {
        let publisher = Self.publisher(.endless), list = publisher.list()
        await list.refreshIfDue()?.value
        #expect(list.current.origins == Self.builtIn)
        #expect(publisher.asked.count == 1)
        #expect(try #require(publisher.endless).read <= 16384 + HostedRoutesEndless.chunk)
    }

    @Test @MainActor func neitherTheCacheNorTheListIsReadOnTheMainThread() async throws {
        try #require(HostedRoutesPublisher.isMainThread())
        let clock = HostedRoutesClock(), readOnMain = Locked<[Bool]>(initialState: [])
        let network = HostedRoutesNetwork(clock: clock), publisher = HostedRoutesPublisher(clock: clock, .list(Self.published))
        let list = HostedRouteList(
            file: Self.file(), publicKey: publisher.key.publicKey.rawRepresentation,
            today: {
                readOnMain.withLock { $0.append(HostedRoutesPublisher.isMainThread()) }
                return HostedRoutesPublisher.date(clock.now)
            },
            fetch: { _ in
                readOnMain.withLock { $0.append(HostedRoutesPublisher.isMainThread()) }
                throw URLError(.timedOut)
            })
        network.reply(Self.main, .says("hello"))
        let rig = await HostedRoutesRig()
        let stream = rig.stream(client: rig.client(HostedRoutesRig.routing(network, list)))
        await clock.advance(to: 1)
        for try await _ in stream {}
        #expect(await Timing.eventually { @Sendable in readOnMain.withLock { $0.count } >= 3 })
        #expect(!readOnMain.withLock { $0 }.contains(true))
    }

    @Test func onlyTheHostedProviderReadsTheList() async throws {
        let rig = await HostedRoutesRig()
        let publisher = HostedRoutesPublisher(clock: rig.clock, .list(Self.published))
        let client = rig.client(HostedRoutesRig.routing(rig.network, publisher.list()))
        for provider in [Provider.anthropic, .openai, .gemini, .bedrock] {
            let stream = client.stream(
                HostedRoutesRig.body(), config: HostedRoutesRig.config(provider, timeout: 15),
                loadCredentials: TemperatureRetryTests.credentials, loadKey: { _, _ in "test-key-not-real" })
            await #expect(throws: (any Error).self) { for try await _ in stream {} }
        }
        #expect(publisher.asked.isEmpty)
        #expect(rig.sent.isEmpty)
    }
}
