import AllInOneIMETestSupport
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore

private final class ReportCounter: NSObject, URLProtocolClient, @unchecked Sendable {
    private let count = Locked(initialState: 0)

    var reports: Int { count.withLock { $0 } }

    private func report() { count.withLock { $0 += 1 } }

    func urlProtocol(_ protocol: URLProtocol, wasRedirectedTo request: URLRequest, redirectResponse: URLResponse) { report() }
    func urlProtocol(_ protocol: URLProtocol, cachedResponseIsValid cachedResponse: CachedURLResponse) { report() }
    func urlProtocol(_ protocol: URLProtocol, didReceive response: URLResponse, cacheStoragePolicy policy: URLCache.StoragePolicy) { report() }
    func urlProtocol(_ protocol: URLProtocol, didLoad data: Data) { report() }
    func urlProtocolDidFinishLoading(_ protocol: URLProtocol) { report() }
    func urlProtocol(_ protocol: URLProtocol, didFailWithError error: Error) { report() }
    func urlProtocol(_ protocol: URLProtocol, didReceive challenge: URLAuthenticationChallenge) { report() }
    func urlProtocol(_ protocol: URLProtocol, didCancel challenge: URLAuthenticationChallenge) { report() }
}

struct StubURLProtocolStopTests {
    static func reports(host: String, stoppedFirst: Bool) throws -> Int {
        let client = ReportCounter()
        let request = URLRequest(url: try #require(URL(string: "https://\(host)/")))
        let stub = StubURLProtocol(request: request, cachedResponse: nil, client: client)
        if stoppedFirst { stub.stopLoading() }
        stub.startLoading()
        return client.reports
    }

    @Test func aRequestStoppedBeforeItStartsReportsNoFailure() throws {
        #expect(try Self.reports(host: "unregistered-stop.test", stoppedFirst: true) == 0)
        #expect(try Self.reports(host: "unregistered-stop.test", stoppedFirst: false) == 1)
    }

    @Test func aRequestStoppedBeforeItStartsReportsNoAnswer() throws {
        let host = "registered-stop.test"
        StubURLProtocol.register(host: host, .init(status: 200, headers: [:], chunks: [Data("a".utf8)]))
        #expect(try Self.reports(host: host, stoppedFirst: true) == 0)
        #expect(StubURLProtocol.requests(host: host).isEmpty)
        #expect(try Self.reports(host: host, stoppedFirst: false) == 3)
    }
}
