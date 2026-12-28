import AllInOneIMETestSupport
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore

@Suite("Hosted routes: on real connections to this machine")
struct HostedRoutesLocalServerAcceptanceTests {
    static func session() -> URLSession { URLSession(configuration: .ephemeral) }

    static func moved(_ request: URLRequest, to server: LocalServer) throws -> URLRequest {
        var request = request
        var parts = try #require(URLComponents(url: server.url, resolvingAgainstBaseURL: false))
        parts.path = request.url?.path ?? ""
        request.url = parts.url
        return request
    }

    static func response(_ status: String = "200 OK", _ headers: [String] = [], _ body: String = "") -> [LocalServer.Step] {
        [.send((["HTTP/1.1 " + status] + headers + ["Content-Length: \(body.utf8.count)", "Connection: close", "", body]).joined(separator: "\r\n"))]
    }

    @Test func theSecondSendHasItsOwnConnectionAndTheFirstIsClosed() async throws {
        let answer = HostedRoutesReply.line("second") + HostedRoutesReply.stop
        let requests = Locked<[String]>(initialState: [])
        let server = try LocalServer { request in
            requests.withLock { $0.append(request) }
            return request.lowercased().contains("x-aio-attempt: first")
                ? [.staySilent] : [.send(LocalServer.header(bodyLength: answer.utf8.count)), .send(answer)]
        }
        defer { server.stop() }
        let session = Self.session(), clock = HostedRoutesClock(), live = HostedTransport.live()
        defer { session.invalidateAndCancel() }
        let routing = HostedRouting(transport: HostedTransport(
            send: { try await live(try Self.moved($0, to: server), $1, $2) }, sleep: { try await clock.sleep($0) }, uptime: { clock.now }))
        let client = ChatClient(bedrock: BedrockClient(session: session, temperatureSupport: TemperatureSupport(file: nil), hosted: routing))
        let stream = client.stream(
            HostedRoutesRig.body(), config: HostedRoutesRig.config(timeout: 60),
            loadCredentials: { _ in throw ProviderError.missingKey(.bedrock) }, loadKey: { _, _ in HostedRoutesRig.token })
        #expect(await Timing.eventually { server.requests == 1 && clock.pending == 2 })
        #expect(server.silencesEnded == 0)
        await clock.advance(to: 5)
        var text = ""
        for try await event in stream { if case let .textDelta(delta) = event { text += delta } }
        #expect(text == "second")
        #expect(await Timing.eventually { server.silencesEnded == 1 })
        #expect(server.requests == 2)
        #expect(requests.withLock { $0 }.allSatisfy { $0.hasPrefix("POST /chat ") })
    }

    @Test func theListIsReadWithoutCookiesOrTheAppsName() async throws {
        let publisher = HostedRoutesPublisher(clock: HostedRoutesClock(), .list([]))
        let list = try HostedRoutesPublisher.json([HostedRoutesRig.third])
        guard case let .files(_, signature) = try publisher.signed(list) else { return }
        let requests = Locked<[String]>(initialState: []), now = Locked(initialState: HostedRoutesPublisher.date(0))
        let server = try LocalServer { request in
            requests.withLock { $0.append(request) }
            let body = String(decoding: request.contains(".sig ") ? signature : list, as: UTF8.self)
            return Self.response("200 OK", ["Set-Cookie: seen=1; Path=/"], body)
        }
        defer { server.stop() }
        let live = HostedRouteList.live()
        let routes = HostedRouteList(
            file: nil, publicKey: publisher.key.publicKey.rawRepresentation, today: { now.withLock { $0 } },
            fetch: { try await live(try Self.moved($0, to: server)) })
        for hours in [0.0, 6] {
            now.withLock { $0 = HostedRoutesPublisher.date(hours * 3600) }
            await routes.refreshIfDue()?.value
            #expect(routes.current.origins == [HostedRoutesRig.third])
        }
        let asked = requests.withLock { $0 }
        #expect(asked.map { $0.split(separator: "\r\n").first.map(String.init) }
            == ["GET /cloud-routes.json HTTP/1.1", "GET /cloud-routes.json.sig HTTP/1.1", "GET /cloud-routes.json HTTP/1.1", "GET /cloud-routes.json.sig HTTP/1.1"])
        for request in asked {
            let headers = request.lowercased().components(separatedBy: "\r\n").dropFirst().filter { !$0.isEmpty }
            let names = Set(headers.compactMap { $0.split(separator: ":").first.map(String.init) })
            #expect(names.isSubset(of: ["host", "accept", "accept-encoding", "accept-language", "user-agent", "connection", "cache-control", "pragma"]), "\(names)")
            #expect(headers.first { $0.hasPrefix("user-agent:") }?.contains(where: \.isNumber) == false)
        }
    }

    @Test(arguments: ["301 Moved Permanently", "302 Found", "307 Temporary Redirect", "308 Permanent Redirect"])
    func aRedirectedListIsAFailure(status: String) async throws {
        let publisher = HostedRoutesPublisher(clock: HostedRoutesClock(), .list([]))
        let list = try HostedRoutesPublisher.json([HostedRoutesRig.third])
        guard case let .files(_, signature) = try publisher.signed(list) else { return }
        let requests = Locked<[String]>(initialState: [])
        let server = try LocalServer { request in
            requests.withLock { $0.append(request) }
            let isSignature = request.contains(".sig ")
            if request.hasPrefix("GET /moved") { return Self.response("200 OK", [], String(decoding: isSignature ? signature : list, as: UTF8.self)) }
            return Self.response(status, ["Location: /moved" + (isSignature ? ".sig" : "")])
        }
        defer { server.stop() }
        let live = HostedRouteList.live()
        let routes = HostedRouteList(
            file: nil, publicKey: publisher.key.publicKey.rawRepresentation, today: { HostedRoutesPublisher.date(0) },
            fetch: { try await live(try Self.moved($0, to: server)) })
        await routes.refreshIfDue()?.value
        #expect(routes.current == .builtIn)
        #expect(requests.withLock { $0 }.count == 1)
        #expect(!requests.withLock { $0 }.contains { $0.hasPrefix("GET /moved") })
    }

    #if canImport(Darwin)
    final class Ended: NSObject, URLSessionDelegate, Sendable {
        let count = Locked(initialState: 0)
        func urlSession(_ session: URLSession, didBecomeInvalidWithError error: (any Error)?) { count.withLock { $0 += 1 } }
    }

    enum Ending: CaseIterable, Sendable { case answered, failed, cancelled }

    @Test(arguments: Ending.allCases)
    func aNewConnectionHasASessionOfItsOwnThatEnds(ending: Ending) async throws {
        let stub = StubHTTP(), given = stub.session(), ended = Ended(), made = Locked<[URLSession]>(initialState: [])
        stub.register(host: "jp.allinoneime.com", .init(status: 200, headers: [:], chunks: [Data("{}".utf8)], failure: ending == .failed ? .networkConnectionLost : nil))
        let asked = Locked(initialState: 0)
        stub.answers { _, _ in
            asked.withLock { $0 += 1 }
            return ending == .cancelled
        }
        let send = HostedTransport.live { configuration in
            let session = URLSession(configuration: configuration, delegate: ended, delegateQueue: nil)
            made.withLock { $0.append(session) }
            return session
        }
        let request = URLRequest(url: try #require(URL(string: HostedRoutesRig.japan + "/me")), timeoutInterval: 60)
        let sending = Task {
            let (body, _) = try await send(request, given, true)
            for try await _ in body {}
        }
        #expect(await Timing.eventually { asked.withLock { $0 } == 1 })
        if ending == .cancelled { sending.cancel() }
        _ = await sending.result
        #expect(made.withLock { $0.count } == 1 && made.withLock { $0.first } !== given)
        #expect(await Timing.eventually { ended.count.withLock { $0 } == 1 })
    }
    #endif
}
