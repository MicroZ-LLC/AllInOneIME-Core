import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing

/// The tests' own HTTP servers (`StubHTTP`) are apart: a request sent on one test's session is never in another test's
/// log and never gets another test's answer, even to the same host, even while both run. The shared table
/// (`StubURLProtocol`'s static functions) neither sees nor answers them.
struct StubHTTPTests {
    /// What came back for a request: the status, or the error's code.
    enum Outcome: Equatable {
        case status(Int)
        case failed(URLError.Code)
        case other
    }

    static func send(_ path: String, host: String, on session: URLSession) async -> Outcome {
        var request = URLRequest(url: URL(string: "https://\(host)\(path)")!)
        request.httpMethod = "POST"
        request.httpBody = Data(path.utf8)
        return await withCheckedContinuation { done in
            session.dataTask(with: request) { _, response, error in
                if let status = (response as? HTTPURLResponse)?.statusCode {
                    done.resume(returning: .status(status))
                } else if let error = error as? URLError {
                    done.resume(returning: .failed(error.code))
                } else {
                    done.resume(returning: .other)
                }
            }.resume()
        }
    }

    static func answer(_ status: Int) -> StubURLProtocol.Response {
        StubURLProtocol.Response(status: status, headers: [:], chunks: [])
    }

    static func paths(_ requests: [URLRequest]) -> [String] { requests.map { $0.url?.path ?? "-" } }

    /// Two servers on one host, and the shared table on it too: each session's requests reach its own server alone,
    /// and each gets its own server's answer.
    @Test func aRequestOnAnotherTestsSessionIsNotSeenOrAnsweredHere() async {
        let host = "api.anthropic.com"
        let mine = StubHTTP(), theirs = StubHTTP()
        mine.register(host: host, Self.answer(201))
        theirs.register(host: host, Self.answer(202))
        StubURLProtocol.register(host: "stub-http-tests.test", Self.answer(203))

        #expect(await Self.send("/theirs", host: host, on: theirs.session()) == .status(202))
        #expect(await Self.send("/mine", host: host, on: mine.session()) == .status(201))
        // The shared table answers no session of a server, even for a host registered there.
        #expect(await Self.send("/shared", host: "stub-http-tests.test", on: theirs.session()) == .failed(.cannotFindHost))

        #expect(Self.paths(mine.requests(host: host)) == ["/mine"])
        #expect(Self.paths(mine.allRequests) == ["/mine"])
        #expect(Self.paths(theirs.allRequests) == ["/theirs", "/shared"])
        #expect(StubURLProtocol.requests(host: "stub-http-tests.test").isEmpty)
        #expect(String(decoding: mine.lastRequest(host: host)?.httpBody ?? Data(), as: UTF8.self) == "/mine")
    }

    /// A host only this test's server answers: another test's session sending there gets no answer from it, and the
    /// request isn't kept here.
    @Test func anotherTestsSessionGetsNoAnswerFromThisTestsServer() async {
        let mine = StubHTTP(), theirs = StubHTTP()
        mine.register(host: "only-mine.test", Self.answer(200))
        #expect(await Self.send("/theirs", host: "only-mine.test", on: theirs.session()) == .failed(.cannotFindHost))
        #expect(mine.allRequests.isEmpty)
        #expect(Self.paths(theirs.requests(host: "only-mine.test")) == ["/theirs"])
        // The shared session doesn't reach a test's server either.
        #expect(await Self.send("/shared", host: "only-mine.test", on: StubURLProtocol.session()) != .status(200))
        #expect(mine.allRequests.isEmpty)
    }

    /// Many servers at once, each sending to the same host from parallel tasks: each keeps exactly its own requests.
    @Test func serversSendingAtOnceKeepOnlyTheirOwn() async {
        let host = "api.anthropic.com"
        let servers = (0..<16).map { _ in StubHTTP() }
        for (index, server) in servers.enumerated() { server.register(host: host, Self.answer(200 + index)) }
        let outcomes = await withTaskGroup(of: (Int, Outcome).self) { group in
            for (index, server) in servers.enumerated() {
                for round in 0..<4 {
                    group.addTask { (index, await Self.send("/\(index)-\(round)", host: host, on: server.session())) }
                }
            }
            return await group.reduce(into: [(Int, Outcome)]()) { $0.append($1) }
        }
        #expect(outcomes.allSatisfy { $0.1 == .status(200 + $0.0) })
        for (index, server) in servers.enumerated() {
            #expect(Set(Self.paths(server.allRequests)) == Set((0..<4).map { "/\(index)-\($0)" }), "server \(index)")
        }
    }

    /// The shared table keeps each host's requests since it was registered, as the older tests read them, but not every
    /// request to any host: it lasts as long as the process, so that list would hold every request of the whole run,
    /// and no test reads it. A test's own server keeps that list (`allRequests`), gone with the server.
    @Test func theSharedTableDoesNotKeepEveryRequest() async {
        let host = "stub-http-history.test"
        StubURLProtocol.register(host: host, Self.answer(200))
        let mine = StubHTTP()
        mine.register(host: host, Self.answer(201))

        #expect(await Self.send("/shared", host: host, on: StubURLProtocol.session()) == .status(200))
        #expect(await Self.send("/mine", host: host, on: mine.session()) == .status(201))

        #expect(Self.paths(StubURLProtocol.requests(host: host)) == ["/shared"])
        let kept = StubURLProtocol.sharedTable.all.count
        #expect(kept == 0, "the shared table kept \(kept) requests to any host")
        #expect(Self.paths(mine.allRequests) == ["/mine"])
    }

    /// A server that is gone answers nothing and keeps nothing; a later server never gets its lane (or its sessions'
    /// requests).
    @Test func aGoneServersSessionsReachNoOne() async {
        var gone: StubHTTP? = StubHTTP()
        gone?.register(host: "gone.test", Self.answer(200))
        let session = gone!.session()
        let lane = gone!.lane
        gone = nil
        let next = StubHTTP()
        next.register(host: "gone.test", Self.answer(204))
        #expect(next.lane != lane)
        #expect(await Self.send("/late", host: "gone.test", on: session) == .failed(.cannotFindHost))
        #expect(next.allRequests.isEmpty)
    }
}
