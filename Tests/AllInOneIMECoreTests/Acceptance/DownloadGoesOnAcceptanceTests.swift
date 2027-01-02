import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

private enum Ending: Sendable { case finishes, hangs, drops }

private struct Answer: Sendable {
    var status: Int
    var headers: [String: String] = [:]
    var body = Data()
    var ending = Ending.finishes
}

private typealias Serve = @Sendable (_ start: Int?) -> Answer

private enum Update {
    static let size = 300_000
    static let file = Data((0..<size).map { UInt8(truncatingIfNeeded: ($0 &* 2_654_435_761) >> 13) })
    static let other = Data(file.map { ~$0 })
    static let github = "github.com", site = "allinoneime.com"
    static let most = 250_000

    static func altered(at index: Int) -> Data {
        var copy = file
        copy[index] ^= 1
        return copy
    }

    static func server(_ data: Data = file) -> Serve {
        { start in
            guard let start else { return Answer(status: 200, body: data) }
            return Answer(status: 206, headers: range(start), body: data.dropFirst(start))
        }
    }

    static func range(_ start: Int, _ end: Int = size - 1, _ total: Int = size) -> [String: String] {
        ["Content-Range": "bytes \(start)-\(end)/\(total)"]
    }

    static func cut(_ serve: @escaping Serve, at end: Int, _ ending: Ending) -> Serve {
        { start in
            var answer = serve(start)
            answer.body = Data(answer.body.prefix(max(0, end - (start ?? 0))))
            answer.ending = ending
            return answer
        }
    }
}

private final class Mirrors: @unchecked Sendable {
    let server = StubHTTP()
    let file = TestScratch.temporary("goes-on-\(UUID().uuidString)")
    private let lock = NSLock()
    private var turns: [String: [Serve]]
    private var log: [(host: String, start: Int?, sent: Int)] = []
    private var shares: [Double] = []

    init(github: [Serve], site: [Serve]) {
        turns = [Update.github: github, Update.site: site]
        server.answers { [weak self] request, loading in
            self?.answer(request, loading)
            return true
        }
    }

    var asked: [(host: String, start: Int?, sent: Int)] { lock.withLock { log } }
    var progress: [Double] { lock.withLock { shares } }
    var total: Int { asked.reduce(0) { $0 + $1.sent } }

    private func answer(_ request: URLRequest, _ loading: StubURLProtocol) {
        guard let url = request.url, let host = url.host else { return }
        let start = request.value(forHTTPHeaderField: "Range").flatMap { Int($0.dropFirst(6).dropLast()) }
        guard let answer = next(host)?(start),
              let head = HTTPURLResponse(url: url, statusCode: answer.status, httpVersion: "HTTP/1.1", headerFields: answer.headers)
        else { return }
        lock.withLock { log.append((host, start, answer.body.count)) }
        loading.client?.urlProtocol(loading, didReceive: head, cacheStoragePolicy: .notAllowed)
        send(Data(answer.body), on: loading)
        switch answer.ending {
        case .finishes: loading.client?.urlProtocolDidFinishLoading(loading)
        case .drops: loading.client?.urlProtocol(loading, didFailWithError: URLError(.networkConnectionLost))
        case .hangs: break
        }
    }

    private func next(_ host: String) -> Serve? {
        lock.withLock { (turns[host]?.count ?? 0) > 1 ? turns[host]?.removeFirst() : turns[host]?.first }
    }

    private func send(_ body: Data, on loading: StubURLProtocol) {
        for from in stride(from: 0, to: body.count, by: 7_001) where loading.isOpen {
            loading.client?.urlProtocol(loading, didLoad: body.subdata(in: from..<min(from + 7_001, body.count)))
        }
    }

    func download() async throws {
        let listed = try #require(URL(string: "https://github.com/MicroZ-LLC/AllInOneIME/releases/download/v9/a.zip"))
        let pace = DownloadPace(firstBytes: 0.4, window: 0.4, bytesPerSecond: 1_000)
        try await DownloadSources(listed: listed, pace: pace).download(
            to: file, expectedSize: Int64(Update.size), configuration: server.session().configuration, allowsLocalHTTP: false,
            check: { guard $0 == PluginLibrary.sha256(Update.file) else { throw LanguagePackError.hashMismatch } },
            progress: { share in self.lock.withLock { self.shares.append(share) } })
    }

    func downloadsTheRightFile() async throws -> Bool {
        try await download()
        return try Data(contentsOf: file) == Update.file
    }
}

@Suite struct DownloadGoesOnAcceptanceTests {
    private static let slow = Update.cut(Update.server(), at: Update.most, .hangs)

    @Test(arguments: [Ending.hangs, .drops])
    private func theOtherSourceSendsOnlyWhatIsMissing(_ ending: Ending) async throws {
        let mirrors = Mirrors(github: [Update.cut(Update.server(), at: Update.most, ending)], site: [Update.server()])
        #expect(try await mirrors.downloadsTheRightFile())
        #expect(mirrors.asked.map(\.host) == [Update.github, Update.site])
        #expect(mirrors.total < Update.size + 100_000, "\(mirrors.total)")
        #expect(mirrors.progress == mirrors.progress.sorted() && mirrors.progress.last == 1, "\(mirrors.progress)")
    }

    @Test func bothSlowAddUp() async throws {
        let mirrors = Mirrors(
            github: [Update.cut(Update.server(), at: 120_000, .hangs), Update.server()],
            site: [Update.cut(Update.server(), at: 200_000, .hangs), Update.server()])
        #expect(try await mirrors.downloadsTheRightFile())
        #expect(mirrors.asked.map(\.host) == [Update.github, Update.site, Update.site])
        #expect(mirrors.total < Update.size + 200_000)
        #expect(mirrors.progress == mirrors.progress.sorted(), "\(mirrors.progress)")
    }

    private static let oddRanges: [@Sendable (Int) -> Answer] = [
        { _ in Answer(status: 200, body: Update.file) },
        { _ in Answer(status: 416, headers: ["Content-Range": "bytes */\(Update.size)"]) },
        { Answer(status: 206, body: Update.file.dropFirst($0)) },
        { Answer(status: 206, headers: Update.range($0 + 1), body: Update.file.dropFirst($0 + 1)) },
        { Answer(status: 206, headers: Update.range($0, Update.size - 1, Update.size + 5), body: Update.file.dropFirst($0)) },
        { Answer(status: 206, headers: Update.range($0, $0 + 99), body: Update.file.dropFirst($0).prefix(100)) },
        { Answer(status: 206, headers: Update.range($0), body: Update.file) },
        { Answer(status: 206, headers: Update.range($0), body: Update.file.dropFirst($0) + Data([1, 2, 3])) },
        { Answer(status: 206, headers: Update.range($0), body: Update.file.dropFirst($0).dropLast(9)) },
        { Answer(status: 206, headers: Update.range($0), body: Update.other.dropFirst($0)) },
    ]

    @Test(arguments: oddRanges.indices)
    func aServerThatCannotGoOnStillGivesTheFile(_ index: Int) async throws {
        let site: Serve = { start in start.map { Self.oddRanges[index]($0) } ?? Answer(status: 200, body: Update.file) }
        let mirrors = Mirrors(github: [Self.slow, { _ in Answer(status: 503) }], site: [site])
        #expect(try await mirrors.downloadsTheRightFile())
        #expect(mirrors.asked.count <= 3, "\(mirrors.asked)")
    }

    @Test(arguments: [400, 403, 404, 412, 500, 501])
    func aServerThatRefusesOnlyTheRangeStillGivesTheFile(_ status: Int) async throws {
        let site: Serve = { start in start == nil ? Answer(status: 200, body: Update.file) : Answer(status: status) }
        let mirrors = Mirrors(github: [Self.slow, { _ in Answer(status: 503) }], site: [site])
        #expect(try await mirrors.downloadsTheRightFile())
    }

    @Test(arguments: [0, 100_000, Update.most - 65_537, Update.most - 1])
    func aWrongByteInTheFirstPartIsNeverKept(_ index: Int) async throws {
        let bad = Update.cut(Update.server(Update.altered(at: index)), at: Update.most, .hangs)
        #expect(try await Mirrors(github: [bad], site: [Update.server()]).downloadsTheRightFile())
    }

    @Test func aWrongFileOnTheSiteIsNeverDelivered() async throws {
        let recovers = Mirrors(github: [Self.slow, Update.server()], site: [Update.server(Update.other)])
        #expect(try await recovers.downloadsTheRightFile())
        let wrong = Mirrors(github: [Self.slow, Update.server(Update.other)], site: [Update.server(Update.other)])
        await #expect(throws: (any Error).self) { try await wrong.download() }
        #expect(wrong.asked.count < 8, "\(wrong.asked)")
    }

    @Test func aLongerOrShorterFileIsNeverDelivered() async throws {
        for data in [Update.file + Data([0]), Update.file.dropLast(), Data()] {
            let mirrors = Mirrors(github: [Update.server(data)], site: [Update.server(data)])
            await #expect(throws: LanguagePackError.self) { try await mirrors.download() }
            #expect(mirrors.asked.count < 6, "\(mirrors.asked)")
        }
    }

    @Test func whatWasThereBeforeIsNotPartOfTheDownload() async throws {
        let mirrors = Mirrors(github: [Update.server()], site: [Update.server()])
        try (Update.file.prefix(200_000) + Data(repeating: 1, count: 400_000)).write(to: mirrors.file)
        #expect(try await mirrors.downloadsTheRightFile())
        #expect(mirrors.asked.map(\.start) == [nil])
    }

    @Test(arguments: [0.0, 0.05, 0.2, 0.39, 0.41, 0.45, 0.6])
    func cancellingEndsItAtOnce(_ delay: Double) async throws {
        let mirrors = Mirrors(github: [Self.slow], site: [Update.cut(Update.server(), at: Update.most + 10, .hangs)])
        let task = Task { try await mirrors.download() }
        try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
        task.cancel()
        let cancelled = Date()
        await #expect(throws: LanguagePackError.cancelled) { try await task.value }
        #expect(Date().timeIntervalSince(cancelled) < 2)
        try await Task.sleep(nanoseconds: 200_000_000)
        let asked = mirrors.asked.count
        try await Task.sleep(nanoseconds: 600_000_000)
        #expect(mirrors.asked.count == asked)
    }

    @Test func aFolderThatIsGoneEndsIt() async throws {
        let mirrors = Mirrors(github: [Update.server()], site: [Update.server()])
        let inside = mirrors.file.appendingPathComponent("gone/a.zip"), url = try #require(URL(string: "https://github.com/a.zip"))
        await #expect(throws: LanguagePackError.self) {
            try await DownloadSources(urls: [url, url]).download(
                to: inside, expectedSize: 9, configuration: mirrors.server.session().configuration, allowsLocalHTTP: false,
                check: { _ in }, progress: { _ in })
        }
        #expect(mirrors.asked.isEmpty)
    }
}
