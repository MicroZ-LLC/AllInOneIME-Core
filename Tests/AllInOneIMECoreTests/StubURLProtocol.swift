import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import os

class StubURLProtocol: URLProtocol, @unchecked Sendable {
    struct Response: Sendable {
        var status: Int
        var headers: [String: String]
        var chunks: [Data]
        var failure: URLError.Code?
    }

    struct Table: Sendable {
        let keepsAll: Bool
        var responses: [String: [Response]] = [:]
        var requests: [String: [URLRequest]] = [:]
        var all: [URLRequest] = []

        mutating func register(host: String, _ answers: [Response]) {
            responses[host] = answers
            requests[host] = []
        }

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

    static var sharedTable: Table { shared.withLock { $0 } }

    private let isStopped = OSAllocatedUnfairLock(initialState: false)

    class var lane: Int? { nil }

    static func register(host: String, _ response: Response) {
        register(host: host, [response])
    }

    static func register(host: String, _ responses: [Response]) {
        shared.withLock { $0.register(host: host, responses) }
    }

    static func lastRequest(host: String) -> URLRequest? {
        shared.withLock { $0.requests[host]?.last }
    }

    static func requests(host: String) -> [URLRequest] {
        shared.withLock { $0.requests[host] ?? [] }
    }

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard !isStopped.withLock({ $0 }) else { return }
        var request = self.request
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
        if let lane = type(of: self).lane, StubHTTP.takes(asked, lane: lane, by: self) { return }
        let response: Response?
        if let lane = type(of: self).lane {
            response = StubHTTP.answer(asked, lane: lane)
        } else {
            response = Self.shared.withLock { $0.answer(asked) }
        }
        load(response)
    }

    func load(_ response: Response?) {
        guard isOpen else { return }
        guard let response, let url = request.url,
              let http = HTTPURLResponse(url: url, statusCode: response.status, httpVersion: "HTTP/1.1",
                                         headerFields: response.headers)
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        if response.failure == nil || !response.chunks.isEmpty {
            client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        }
        for chunk in response.chunks {
            client?.urlProtocol(self, didLoad: chunk)
        }
        if let failure = response.failure {
            client?.urlProtocol(self, didFailWithError: URLError(failure))
            return
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    var isOpen: Bool { !isStopped.withLock { $0 } }

    override func stopLoading() {
        isStopped.withLock { $0 = true }
    }
}

final class StubHTTP: @unchecked Sendable {
    private struct Entry: Sendable {
        weak var server: StubHTTP?
    }

    private struct Lanes: Sendable {
        var next = 1
        var servers: [Int: Entry] = [:]
    }

    private static let lanes = OSAllocatedUnfairLock(initialState: Lanes())

    let lane: Int
    private let table = OSAllocatedUnfairLock(initialState: StubURLProtocol.Table(keepsAll: true))
    private let answerer = OSAllocatedUnfairLock<(@Sendable (URLRequest, StubURLProtocol) -> Bool)?>(initialState: nil)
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

    func register(host: String, _ responses: [StubURLProtocol.Response]) {
        table.withLock { $0.register(host: host, responses) }
    }

    func lastRequest(host: String) -> URLRequest? {
        table.withLock { $0.requests[host]?.last }
    }

    func requests(host: String) -> [URLRequest] {
        table.withLock { $0.requests[host] ?? [] }
    }

    var allRequests: [URLRequest] {
        table.withLock { $0.all }
    }

    func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [protocolClass]
        return URLSession(configuration: configuration)
    }

    func answers(with answerer: @escaping @Sendable (URLRequest, StubURLProtocol) -> Bool) {
        self.answerer.withLock { $0 = answerer }
    }

    static func takes(_ request: URLRequest, lane: Int, by loading: StubURLProtocol) -> Bool {
        let server = lanes.withLock { $0.servers[lane]?.server }
        return server?.answerer.withLock { $0 }?(request, loading) ?? false
    }

    static func answer(_ request: URLRequest, lane: Int) -> StubURLProtocol.Response? {
        let server = lanes.withLock { $0.servers[lane]?.server }
        return server?.table.withLock { $0.answer(request) }
    }
}

final class StubLane<Digits: StubLaneDigits>: StubURLProtocol, @unchecked Sendable {
    override class var lane: Int? { Digits.number }
}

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
    static func digits(_ number: Int) -> any StubLaneDigits.Type {
        if number <= 1 { return StubLaneEnd.self }
        func wrap<Rest: StubLaneDigits>(_: Rest.Type) -> any StubLaneDigits.Type {
            number % 2 == 0 ? StubLaneZero<Rest>.self : StubLaneOne<Rest>.self
        }
        return wrap(digits(number / 2))
    }

    static func protocolClass(lane: Int) -> AnyClass {
        func make<Digits: StubLaneDigits>(_: Digits.Type) -> AnyClass { StubLane<Digits>.self }
        return make(digits(lane))
    }
}
