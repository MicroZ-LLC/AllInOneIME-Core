import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import os

// The tests' HTTP servers: canned responses by host, requests kept, nothing sent over the network.
//
// Two ways to use them:
// - `StubHTTP()`, one test's own server. Its sessions (`StubHTTP.session()`) reach it alone, and it hears from them alone:
//   a test reads only its own requests and answers only its own, whatever runs beside it. Use this.
// - `StubURLProtocol`'s static functions, one table for the whole test process. A test that runs in parallel with
//   another one on the same host reads the other's requests, and its `register` drops them or replaces the other's
//   answers. It keeps each host's requests since the host was registered, and no list of every request (it would grow
//   for the whole run). The older tests still use it (plan row 34 moves them to `StubHTTP`).

/// Serves canned responses keyed by host: the URL protocol of every stub session. A session of `StubURLProtocol.session()`
/// uses the shared table (the static functions); a session of a `StubHTTP` uses that server's own table.
class StubURLProtocol: URLProtocol, @unchecked Sendable {
    struct Response: Sendable {
        var status: Int
        var headers: [String: String]
        var chunks: [Data]
    }

    /// One server's table: what each host answers, and what it was asked.
    struct Table: Sendable {
        /// Whether it keeps `all`. A `StubHTTP`'s table does (`allRequests`), and is gone with its test; the shared
        /// table doesn't, as it lasts as long as the test process and no test reads its list.
        let keepsAll: Bool
        /// What the host answers, in turn; the last one again after that.
        var responses: [String: [Response]] = [:]
        /// What it was asked since it was registered, in order.
        var requests: [String: [URLRequest]] = [:]
        /// Every request, to any host, in order (registering a host doesn't drop them); none unless `keepsAll`.
        var all: [URLRequest] = []

        mutating func register(host: String, _ answers: [Response]) {
            responses[host] = answers
            requests[host] = []
        }

        /// `request` kept, and the answer of its host (nil: none registered, or none left).
        mutating func answer(_ request: URLRequest) -> Response? {
            let host = request.url?.host ?? ""
            requests[host, default: []].append(request)
            if keepsAll { all.append(request) }
            guard let next = responses[host]?.first else { return nil }
            if responses[host]!.count > 1 { responses[host]!.removeFirst() }
            return next
        }
    }

    private static let shared = OSAllocatedUnfairLock(initialState: Table(keepsAll: false))

    /// The shared table as it is now (a copy): for the stub's own tests.
    static var sharedTable: Table { shared.withLock { $0 } }

    /// The `StubHTTP` this class serves (`StubHTTP.lane`); nil: the shared table.
    class var lane: Int? { nil }

    static func register(host: String, _ response: Response) {
        register(host: host, [response])
    }

    /// `responses` in turn, one a request (a request sent again gets the next).
    static func register(host: String, _ responses: [Response]) {
        shared.withLock { $0.register(host: host, responses) }
    }

    static func lastRequest(host: String) -> URLRequest? {
        shared.withLock { $0.requests[host]?.last }
    }

    /// Every request to `host` since it was registered, their bodies as `httpBody`.
    static func requests(host: String) -> [URLRequest] {
        shared.withLock { $0.requests[host] ?? [] }
    }

    /// A session on the shared table.
    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var request = self.request
        // URLSession hands the body over as a stream, which reads once: kept as data, for every look at it.
        if request.httpBody == nil, let stream = request.httpBodyStream {
            var data = Data(), buffer = [UInt8](repeating: 0, count: 4096)
            stream.open()
            while true {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                data.append(buffer, count: count)
            }
            stream.close()
            request.httpBody = data
        }
        let asked = request
        let response: Response?
        if let lane = type(of: self).lane {
            response = StubHTTP.answer(asked, lane: lane)
        } else {
            response = Self.shared.withLock { $0.answer(asked) }
        }
        guard let response, let url = request.url,
              let http = HTTPURLResponse(url: url, statusCode: response.status, httpVersion: "HTTP/1.1",
                                         headerFields: response.headers)
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        for chunk in response.chunks {
            client?.urlProtocol(self, didLoad: chunk)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

/// One test's HTTP server. Its sessions (`session()`) name a URL protocol class that belongs to this server alone (its
/// lane: a class made for it, never made again in the process), and URLSession hands a request only to the classes its
/// own configuration names. So a request from another test's session never reaches this server's table, and a request
/// from this server's sessions reaches no other table: by construction, not by running tests one at a time. Keep it
/// (a stored property of the test or its rig) for as long as its sessions send: once it is gone, their requests fail
/// (`URLError.cannotFindHost`) and are kept nowhere.
final class StubHTTP: @unchecked Sendable {
    private struct Entry: Sendable {
        weak var server: StubHTTP?
    }

    private struct Lanes: Sendable {
        var next = 1
        var servers: [Int: Entry] = [:]
    }

    private static let lanes = OSAllocatedUnfairLock(initialState: Lanes())

    /// This server's number; its URL protocol class is `StubLane` of it.
    let lane: Int
    private let table = OSAllocatedUnfairLock(initialState: StubURLProtocol.Table(keepsAll: true))
    private let protocolClass: AnyClass

    init() {
        let lane = Self.lanes.withLock { lanes in
            defer { lanes.next += 1 }
            return lanes.next
        }
        self.lane = lane
        protocolClass = StubLanes.protocolClass(lane: lane)
        Self.lanes.withLock { $0.servers[lane] = Entry(server: self) }
    }

    deinit {
        let lane = lane
        Self.lanes.withLock { _ = $0.servers.removeValue(forKey: lane) }
    }

    func register(host: String, _ response: StubURLProtocol.Response) {
        register(host: host, [response])
    }

    /// `responses` in turn, one a request (a request sent again gets the next); the host's requests so far dropped.
    func register(host: String, _ responses: [StubURLProtocol.Response]) {
        table.withLock { $0.register(host: host, responses) }
    }

    func lastRequest(host: String) -> URLRequest? {
        table.withLock { $0.requests[host]?.last }
    }

    /// Every request to `host` since it was registered, their bodies as `httpBody`.
    func requests(host: String) -> [URLRequest] {
        table.withLock { $0.requests[host] ?? [] }
    }

    /// Every request this server's sessions sent, to any host, in order.
    var allRequests: [URLRequest] {
        table.withLock { $0.all }
    }

    /// A new session whose requests come to this server alone.
    func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [protocolClass]
        return URLSession(configuration: configuration)
    }

    /// `request`, sent on a session of server `lane`, kept by it and answered; nil if it is gone or the host has no answer.
    static func answer(_ request: URLRequest, lane: Int) -> StubURLProtocol.Response? {
        let server = lanes.withLock { $0.servers[lane]?.server }
        return server?.table.withLock { $0.answer(request) }
    }
}

/// The URL protocol class of one `StubHTTP`: a class of its own for each lane, `Digits` its number written in binary
/// (`StubLanes.protocolClass`). Generic classes are the one way to make new classes while the tests run, on Apple's
/// Foundation and on Linux's alike.
final class StubLane<Digits: StubLaneDigits>: StubURLProtocol, @unchecked Sendable {
    override class var lane: Int? { Digits.number }
}

/// A number as a type: `StubLaneOne<StubLaneZero<StubLaneEnd>>` is 0b101 = 5 (the end is the leading 1).
protocol StubLaneDigits {
    static var number: Int { get }
}

enum StubLaneEnd: StubLaneDigits {
    static var number: Int { 1 }
}

enum StubLaneZero<Rest: StubLaneDigits>: StubLaneDigits {
    static var number: Int { Rest.number * 2 }
}

enum StubLaneOne<Rest: StubLaneDigits>: StubLaneDigits {
    static var number: Int { Rest.number * 2 + 1 }
}

enum StubLanes {
    /// The type of `number` (1 or more).
    static func digits(_ number: Int) -> any StubLaneDigits.Type {
        if number <= 1 { return StubLaneEnd.self }
        func wrap<Rest: StubLaneDigits>(_: Rest.Type) -> any StubLaneDigits.Type {
            number % 2 == 0 ? StubLaneZero<Rest>.self : StubLaneOne<Rest>.self
        }
        return wrap(digits(number / 2))
    }

    /// Lane `lane`'s URL protocol class.
    static func protocolClass(lane: Int) -> AnyClass {
        func make<Digits: StubLaneDigits>(_: Digits.Type) -> AnyClass { StubLane<Digits>.self }
        return make(digits(lane))
    }
}
