import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

private struct FileHost: Sendable {
    enum Ranges: Sendable { case honoured, ignored, refused, mislabelled, wrongStart }

    var file: Data
    var ranges = Ranges.honoured
    var stalls: [Int] = []
    var redirects = false
}

private final class TwoHosts: @unchecked Sendable {
    static let size = 400_000
    static let whole = Data((0..<size).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ $0 >> 8) })
    static let github = "github.com", site = "allinoneime.com", storage = "storage.test"

    private let server = StubHTTP()
    private let lock = NSLock()
    private var hosts: [String: FileHost]
    private var log: [(host: String, start: Int, sent: Int)] = []
    private var shares: [Double] = []

    init(github: FileHost, site: FileHost) {
        hosts = [Self.github: github, Self.site: site]
        server.answers { [weak self] request, loading in
            self?.answer(request, loading)
            return true
        }
    }

    var asked: [String] { lock.withLock { log.map { "\($0.host) \($0.start)" } } }
    var sent: Int { lock.withLock { log.reduce(0) { $0 + $1.sent } } }
    var progress: [Double] { lock.withLock { shares } }

    private func answer(_ request: URLRequest, _ loading: StubURLProtocol) {
        guard let url = request.url, let name = url.host else { return }
        let owner = name == Self.storage ? Self.github : name
        guard let host = lock.withLock({ hosts[owner] }) else { return }
        if host.redirects, name != Self.storage, let moved = URL(string: "https://\(Self.storage)\(url.path)"),
           let head = HTTPURLResponse(url: url, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: ["Location": moved.absoluteString]) {
            var next = URLRequest(url: moved)
            next.httpMethod = "GET"
            loading.client?.urlProtocol(loading, wasRedirectedTo: next, redirectResponse: head)
            return
        }
        let asked = request.value(forHTTPHeaderField: "Range").flatMap { Int($0.dropFirst("bytes=".count).dropLast()) } ?? 0
        let start = host.ranges == .ignored ? 0 : asked
        if asked > 0, host.ranges == .refused { return send(Data(), 416, [:], for: owner, from: asked, on: loading, ends: true) }
        let stall = lock.withLock { hosts[owner]?.stalls.isEmpty == false ? hosts[owner]?.stalls.removeFirst() : nil }
        let end = max(start, stall ?? host.file.count)
        var headers: [String: String] = [:]
        if start > 0 {
            let said = host.ranges == .wrongStart ? start - 1 : start
            headers["Content-Range"] = host.ranges == .mislabelled ? nil : "bytes \(said)-\(Self.size - 1)/\(Self.size)"
        }
        send(host.file.subdata(in: start..<end), start > 0 ? 206 : 200, headers, for: owner, from: asked, on: loading, ends: stall == nil)
    }

    private func send(
        _ data: Data, _ status: Int, _ headers: [String: String], for host: String, from start: Int, on loading: StubURLProtocol, ends: Bool
    ) {
        guard let url = loading.request.url,
              let head = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)
        else { return }
        lock.withLock { log.append((host, start, data.count)) }
        loading.client?.urlProtocol(loading, didReceive: head, cacheStoragePolicy: .notAllowed)
        for from in stride(from: 0, to: data.count, by: 30_000) {
            loading.client?.urlProtocol(loading, didLoad: data.subdata(in: from..<min(from + 30_000, data.count)))
        }
        if ends { loading.client?.urlProtocolDidFinishLoading(loading) }
    }

    func download() async throws -> Data {
        let file = TestScratch.temporary("continues-\(UUID().uuidString)")
        let listed = try #require(URL(string: "https://github.com/MicroZ-LLC/AllInOneIME/releases/download/v9/a.zip"))
        try await DownloadSources(listed: listed, pace: DownloadPace(firstBytes: 0.5, window: 0.5, bytesPerSecond: 20_000)).download(
            to: file, expectedSize: Int64(Self.size), configuration: server.session().configuration, allowsLocalHTTP: false,
            check: { guard $0 == PluginLibrary.sha256(Self.whole) else { throw LanguagePackError.hashMismatch } },
            progress: { share in self.lock.withLock { self.shares.append(share) } })
        return try Data(contentsOf: file)
    }
}

@Suite struct DownloadContinuesTests {
    private static let whole = TwoHosts.whole, size = TwoHosts.size, overlap = 65_536
    private static let most = 380_000

    private static func altered(_ range: Range<Int>) -> Data {
        var file = whole
        for index in range { file[index] ^= 0xFF }
        return file
    }

    @Test func theSiteGoesOnFromWhatGitHubSentBeforeItSlowedDown() async throws {
        let hosts = TwoHosts(github: FileHost(file: Self.whole, stalls: [Self.most]), site: FileHost(file: Self.whole))
        #expect(try await hosts.download() == Self.whole)
        #expect(hosts.asked == ["github.com 0", "allinoneime.com \(Self.most - Self.overlap)"])
        #expect(hosts.sent == Self.size + Self.overlap)
        #expect(hosts.progress == hosts.progress.sorted() && hosts.progress.last == 1, "\(hosts.progress)")
    }

    @Test func theSecondChanceGoesOnFromWhatBothSent() async throws {
        let hosts = TwoHosts(
            github: FileHost(file: Self.whole, stalls: [200_000]), site: FileHost(file: Self.whole, stalls: [300_000]))
        #expect(try await hosts.download() == Self.whole)
        #expect(hosts.asked == ["github.com 0", "allinoneime.com \(200_000 - Self.overlap)", "github.com \(300_000 - Self.overlap)"])
        #expect(hosts.sent == Self.size + 2 * Self.overlap)
    }

    #if canImport(Darwin)
    @Test func aRedirectKeepsWhereToGoOnFrom() async throws {
        let hosts = TwoHosts(
            github: FileHost(file: Self.whole, stalls: [200_000], redirects: true), site: FileHost(file: Self.whole, stalls: [150_000]))
        #expect(try await hosts.download() == Self.whole)
        #expect(hosts.asked.last == "github.com \(200_000 - Self.overlap)")
    }
    #endif

    @Test func aSiteThatSendsItWholeAndStallsLosesNothing() async throws {
        let hosts = TwoHosts(
            github: FileHost(file: Self.whole, stalls: [Self.most]), site: FileHost(file: Self.whole, ranges: .ignored, stalls: [90_000]))
        #expect(try await hosts.download() == Self.whole)
        #expect(hosts.asked.last == "github.com \(Self.most - Self.overlap)")
    }

    @Test(arguments: [FileHost.Ranges.refused, .mislabelled, .wrongStart, .ignored])
    private func aSiteThatCannotGoOnSendsItWhole(_ ranges: FileHost.Ranges) async throws {
        let hosts = TwoHosts(github: FileHost(file: Self.whole, stalls: [Self.most]), site: FileHost(file: Self.whole, ranges: ranges))
        #expect(try await hosts.download() == Self.whole)
        #expect(!hosts.asked.dropFirst().contains { $0.hasPrefix("github.com") }, "\(hosts.asked)")
    }

    @Test func anotherFileIsNotPutAfterTheFirst() async throws {
        let other = Data(repeating: 7, count: Self.size)
        let hosts = TwoHosts(github: FileHost(file: Self.whole, stalls: [Self.most]), site: FileHost(file: other))
        #expect(try await hosts.download() == Self.whole)
        #expect(hosts.asked == ["github.com 0", "allinoneime.com \(Self.most - Self.overlap)", "allinoneime.com 0", "github.com 0"])
    }

    @Test(arguments: [0..<100, 100_000..<100_001, 370_000..<370_001])
    func aFirstPartThatWasWrongIsFetchedAgain(_ wrong: Range<Int>) async throws {
        let hosts = TwoHosts(github: FileHost(file: Self.altered(wrong), stalls: [Self.most]), site: FileHost(file: Self.whole))
        #expect(try await hosts.download() == Self.whole)
        #expect(hosts.asked.last == "allinoneime.com 0")
    }

    @Test func aFirstPartNoLongerThanTheCheckStartsOver() async throws {
        let hosts = TwoHosts(github: FileHost(file: Self.whole, stalls: [Self.overlap]), site: FileHost(file: Self.whole))
        #expect(try await hosts.download() == Self.whole)
        #expect(hosts.asked == ["github.com 0", "allinoneime.com 0"])
    }
}
