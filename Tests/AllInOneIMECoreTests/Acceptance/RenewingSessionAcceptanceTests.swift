#if canImport(Darwin)
import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

final class ConnectionStub: URLProtocol, @unchecked Sendable {
    static let body = "0123456789"
    private static let held = Locked<[String: ConnectionStub]>(initialState: [:])

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    static func session(delegate: URLSessionDelegate? = nil) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ConnectionStub.self]
        return URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
    }

    static func holds(_ path: String) -> Bool { held.withLock { $0[path] != nil } }

    static func sendBody(_ path: String) { held.withLock { $0[path] }?.begin(200) }

    static func release(_ path: String, _ error: URLError? = nil) {
        guard let stub = held.withLock({ $0.removeValue(forKey: path) }) else { return }
        if let error { stub.fail(error) } else { stub.answer(200) }
    }

    override func startLoading() {
        guard let url = request.url, let host = url.host else { return }
        switch host {
        case "held.test": Self.held.withLock { $0[url.path] = self }
        case "lost.test": fail(URLError(.networkConnectionLost))
        case "bad.test": answer(400)
        case "down.test": answer(503)
        case "fine.test": answer(200)
        case "stalls.test":
            begin(200)
            fail(URLError(.timedOut))
        default: fail(URLError(.timedOut))
        }
    }

    private func begin(_ status: Int) {
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"]) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(Self.body.utf8))
    }

    private func answer(_ status: Int) {
        begin(status)
        client?.urlProtocolDidFinishLoading(self)
    }

    private func fail(_ error: URLError) { client?.urlProtocol(self, didFailWithError: error) }

    override func stopLoading() {
        guard let path = request.url?.path else { return }
        Self.held.withLock { $0[path] = nil }
    }
}

struct RenewingSessionAcceptanceTests {
    static let region = "us-east-1"
    static let origin = "https://bedrock-runtime.us-east-1.amazonaws.com"

    struct Rig {
        let made: Locked<[URLSession]>
        let client: BedrockClient

        init(patience: TimeInterval = RenewingSession.patience) {
            let made = Locked<[URLSession]>(initialState: [])
            self.made = made
            client = BedrockClient(sessions: RenewingSession(patience: patience) { delegate in
                let session = ConnectionStub.session(delegate: delegate)
                made.withLock { $0.append(session) }
                return session
            })
        }

        var sessionsMade: Int { made.withLock { $0.count } }
    }

    static func request(_ host: String, _ path: String = "/", limit: TimeInterval = 30) throws -> URLRequest {
        URLRequest(url: try #require(URL(string: "https://\(host)\(path)")), timeoutInterval: limit)
    }

    static func ask(_ request: URLRequest, on session: URLSession) async throws -> String {
        let (bytes, _) = try await HTTPStream.bytes(for: request, session: session)
        var data = Data()
        for try await byte in bytes { data.append(byte) }
        return String(decoding: data, as: UTF8.self)
    }

    static func hold(on session: URLSession) async throws -> (path: String, task: Task<String, Error>) {
        let path = "/" + UUID().uuidString
        let request = try request("held.test", path)
        let task = Task { try await ask(request, on: session) }
        #expect(await until { ConnectionStub.holds(path) }, "the request didn't start")
        return (path, task)
    }

    static func until(_ condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(20)
        while !condition() {
            if Date() >= deadline { return false }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        return true
    }

    static func expectTimeOut(_ host: String = "stuck.test", limit: TimeInterval = 30, on session: URLSession) async throws {
        let request = try request(host, limit: limit)
        await #expect(throws: URLError.self) { try await ask(request, on: session) }
    }

    @Test(arguments: ["stuck.test", "stalls.test"])
    func theRequestAfterATimeOutOfFiveSecondsOrMoreUsesANewSession(host: String) async throws {
        let rig = Rig()
        let first = rig.client.session
        #expect(rig.client.session === first && rig.sessionsMade == 1, "one session is shared")
        try await Self.expectTimeOut(host, on: first)
        let second = rig.client.session
        #expect(second !== first && rig.sessionsMade == 2)
        #expect(try await Self.ask(Self.request("fine.test"), on: second) == ConnectionStub.body)
        #expect(rig.client.session === second)
    }

    @Test func aModelRequestThatTimesOutRenewsTheSession() async {
        let rig = Rig()
        let first = rig.client.session
        let body = ConverseRequest(system: [.init("Be brief.")], messages: [.init(role: "user", text: "Hi")],
                                   inferenceConfig: .init(maxTokens: 10, temperature: nil))
        let credentials = AWSCredentials(accessKeyId: "AKIDTEST", secretAccessKey: "test-secret")
        let events = rig.client.converseStream(body, modelId: "test-model", region: Self.region, credentials: credentials, timeout: 30)
        await #expect(throws: (any Error).self) { for try await _ in events {} }
        #expect(rig.client.session !== first && rig.sessionsMade == 2)
    }

    @Test func requestsStillRunningOnTheOldSessionFinishAndItStillTakesTasks() async throws {
        let rig = Rig()
        let first = rig.client.session
        let running = try await Self.hold(on: first)
        try await Self.expectTimeOut(on: first)
        #expect(rig.client.session !== first)
        #expect(try await Self.ask(Self.request("fine.test"), on: first) == ConnectionStub.body, "a task made late on the old session")
        ConnectionStub.release(running.path)
        #expect(try await running.task.value == ConnectionStub.body)
    }

    @Test(arguments: ["lost.test", "bad.test", "down.test", "fine.test"])
    func whatIsNoTimeOutKeepsTheSession(host: String) async throws {
        let rig = Rig()
        let first = rig.client.session
        _ = try? await Self.ask(Self.request(host), on: first)
        #expect(rig.client.session === first && rig.sessionsMade == 1, "\(host)")
    }

    @Test func aRequestCancelledAtOnceKeepsTheSession() async throws {
        let rig = Rig()
        let first = rig.client.session
        let running = try await Self.hold(on: first)
        running.task.cancel()
        _ = await running.task.result
        #expect(rig.client.session === first && rig.sessionsMade == 1)
    }

    @Test func severalTimeOutsOfOneSessionMakeOneNewOne() async throws {
        let rig = Rig()
        let first = rig.client.session
        var running: [(path: String, task: Task<String, Error>)] = []
        for _ in 0..<4 { running.append(try await Self.hold(on: first)) }
        for request in running { ConnectionStub.release(request.path, URLError(.timedOut)) }
        for request in running { _ = await request.task.result }
        let second = rig.client.session
        #expect(second !== first && rig.client.session === second && rig.sessionsMade == 2, "\(rig.sessionsMade)")
    }

    @Test func aTimeOutOfTheOldSessionAfterTheRenewalChangesNothing() async throws {
        let rig = Rig()
        let first = rig.client.session
        let late = try await Self.hold(on: first)
        try await Self.expectTimeOut(on: first)
        let second = rig.client.session
        ConnectionStub.release(late.path, URLError(.timedOut))
        _ = await late.task.result
        #expect(second !== first && rig.client.session === second && rig.sessionsMade == 2)
        try await Self.expectTimeOut(on: second)
        #expect(rig.client.session !== second && rig.sessionsMade == 3, "the new one is left the same way")
    }

    @Test func aClientMadeWithASessionKeepsIt() async throws {
        let session = ConnectionStub.session()
        let client = BedrockClient(session: session)
        for _ in 0..<2 { try await Self.expectTimeOut(on: client.session) }
        #expect(client.session === session)
    }

    @Test func aTimeOutOfTheWarmUpCounts() async throws {
        let rig = Rig()
        let first = rig.client.session, url = try #require(URL(string: Self.origin))
        rig.client.warmth.succeeded.remember(Self.origin + ":443")
        let head = try #require(rig.client.warmth.prepare(url, session: first))
        #expect(rig.client.session === first)
        #expect(head.start(), "the warm-up didn't start")
        #expect(await Self.until { rig.client.session !== first }, "the warm-up's time-out kept the session")
        #expect(rig.sessionsMade == 2)
    }
}
#endif
