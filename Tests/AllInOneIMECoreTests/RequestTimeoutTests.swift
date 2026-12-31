import AllInOneIMETestSupport
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore

struct RequestTimeoutTests {
    enum Way: CaseIterable, Sendable {
        case streamed
        case streamedRefusingRedirects
        case streamedRefusingRedirectsAndAuthentication
        case whole
        case wholeRefusingRedirects

        var isWhole: Bool { self == .whole || self == .wholeRefusingRedirects }

        var redirect: (@Sendable (URLRequest) -> URLRequest?)? {
            if self == .streamed || self == .whole { return nil }
            return { _ in nil }
        }

        func load(_ request: URLRequest, session: URLSession, into received: Locked<[UInt8]?>) async throws {
            if isWhole {
                let (data, _) = try await HTTPStream.data(for: request, session: session, redirect: redirect)
                received.withLock { $0 = Array(data) }
                return
            }
            let (body, _) = try await HTTPStream.bytes(
                for: request, session: session, redirect: redirect,
                refusesAuthentication: self == .streamedRefusingRedirectsAndAuthentication)
            received.withLock { $0 = [] }
            for try await byte in body { received.withLock { $0?.append(byte) } }
        }
    }

    enum End: Equatable, Sendable {
        case wholeAnswer
        case failed(URLError.Code)
        case failedOtherwise(String)
        case stillWaiting
    }

    struct Loaded: Sendable {
        let end: End
        let text: String?
        let took: TimeInterval
        let serversLongestSilence: TimeInterval
    }

    static let wellOverTheLimit: TimeInterval = 20

    static func loaded(by way: Way, limit: TimeInterval? = nil, sessionsLimit: TimeInterval = 60,
                       waiting: TimeInterval = wellOverTheLimit, from answer: [LocalServer.Step]) async throws -> Loaded {
        var attemptsLeft = 5
        while true {
            let loaded = try await attempt(way, limit: limit, sessionsLimit: sessionsLimit, waiting: waiting, from: answer)
            attemptsLeft -= 1
            let serverKeptItsPace = loaded.serversLongestSilence < (limit ?? sessionsLimit) / 2
            if serverKeptItsPace || attemptsLeft == 0 { return loaded }
        }
    }

    private static func attempt(_ way: Way, limit: TimeInterval?, sessionsLimit: TimeInterval, waiting: TimeInterval,
                                from answer: [LocalServer.Step]) async throws -> Loaded {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = sessionsLimit
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let server = try LocalServer { _ in answer }
        defer { server.stop() }
        let request = limit.map { URLRequest(url: server.url, timeoutInterval: $0) } ?? URLRequest(url: server.url)
        let received = Locked<[UInt8]?>(initialState: nil), end = Locked(initialState: End.stillWaiting)
        let started = Date()
        let loading = Task {
            do {
                try await way.load(request, session: session, into: received)
                end.withLock { $0 = .wholeAnswer }
            } catch let error as URLError {
                end.withLock { $0 = .failed(error.code) }
            } catch {
                end.withLock { $0 = .failedOtherwise("\(error)") }
            }
        }
        defer { loading.cancel() }
        _ = await Timing.eventually(within: waiting) { end.withLock { $0 != .stillWaiting } }
        return Loaded(end: end.withLock { $0 }, text: received.withLock { $0.map { String(decoding: $0, as: UTF8.self) } },
                      took: Date().timeIntervalSince(started), serversLongestSilence: server.longestSilence)
    }

    @Test(arguments: Way.allCases, [1, 1.9])
    func aServerThatNeverAnswersTimesOutAtTheRequestsLimit(way: Way, limit: TimeInterval) async throws {
        let loaded = try await Self.loaded(by: way, limit: limit, from: [.staySilent])
        #expect(loaded.end == .failed(.timedOut))
        #expect(loaded.text == nil)
        #expect(loaded.took > limit * 0.75)
    }

    @Test(arguments: Way.allCases)
    func aBodyThatStopsComingTimesOutAtTheRequestsLimit(way: Way) async throws {
        let loaded = try await Self.loaded(by: way, limit: 5,
                                           from: [.send(LocalServer.header(bodyLength: 100)), .send("first"), .staySilent])
        #expect(loaded.end == .failed(.timedOut))
        #expect(loaded.text == (way.isWhole ? nil : "first"))
    }

    @Test(arguments: Way.allCases)
    func aSlowButSteadyAnswerArrivesWhole(way: Way) async throws {
        let limit: TimeInterval = 4, pieces = (1...12).map { "piece \($0)\n" }
        let loaded = try await Self.loaded(by: way, limit: limit, waiting: 60,
                                           from: [.send(LocalServer.header(bodyLength: pieces.joined().utf8.count))]
                                               + pieces.flatMap { [.pause(limit / 8), .send($0)] })
        #expect(loaded.end == .wholeAnswer, "the server's longest silence: \(loaded.serversLongestSilence) s")
        #expect(loaded.text == pieces.joined())
        #expect(loaded.took > limit)
    }

    @Test(arguments: Way.allCases)
    func aRequestWithoutALimitOfItsOwnKeepsTheSessions(way: Way) async throws {
        let loaded = try await Self.loaded(by: way, sessionsLimit: 1, from: [.staySilent])
        #expect(loaded.end == .failed(.timedOut))
        #expect(loaded.text == nil)
    }
}
