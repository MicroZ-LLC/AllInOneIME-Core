import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

@Suite struct DownloadSourcesTests {
    private static let listed = URL(
        string: "https://github.com/MicroZ-LLC/AllInOneIME-languages/releases/download/zh-pinyin-1.1.0/zh-pinyin-1.1.0.tar.xz")!
    private static let pack = Data((0..<4000).map { UInt8($0 % 251) })
    private static let quick = DownloadPace(firstBytes: 0.3, window: 0.3, bytesPerSecond: 1000)

    private func file() -> URL { TestScratch.temporary("download-\(UUID().uuidString)") }

    private func download(from server: StubHTTP, to file: URL, pace: DownloadPace = quick) async throws {
        try await DownloadSources(listed: Self.listed, pace: pace).download(
            to: file, expectedSize: Int64(Self.pack.count), configuration: server.session().configuration, allowsLocalHTTP: false,
            check: { guard $0 == PluginLibrary.sha256(Self.pack) else { throw LanguagePackError.hashMismatch } }, progress: { _ in })
    }

    private static func answer(_ data: Data, status: Int = 200, failure: URLError.Code? = nil) -> StubURLProtocol.Response {
        StubURLProtocol.Response(status: status, headers: [:], chunks: data.isEmpty ? [] : [data], failure: failure)
    }

    @Test func aReleaseFileHasACopyOnTheSite() {
        #expect(DownloadSources(listed: Self.listed).urls.map(\.absoluteString) == [
            Self.listed.absoluteString, "https://allinoneime.com/download/zh-pinyin-1.1.0.tar.xz",
        ])
    }

    @Test(arguments: [
        "https://github.com/someone/AllInOneIME/releases/download/v1/a.zip",
        "https://github.com/MicroZ-LLC/AllInOneIME-plugins/releases/download/v1/a.zip",
        "https://github.com/MicroZ-LLC/AllInOneIME/releases/download/v1/../a.zip",
        "https://github.com/MicroZ-LLC/AllInOneIME/releases/download/v1/%2E%2E%2Fa.zip",
        "https://github.com/MicroZ-LLC/AllInOneIME/releases/download/v1/",
        "http://github.com/MicroZ-LLC/AllInOneIME/releases/download/v1/a.zip",
        "https://allinoneime.com/download/a.zip",
        "http://127.0.0.1:8765/a.zip",
    ]) func nothingElseHasACopy(_ address: String) throws {
        let url = try #require(URL(string: address))
        #expect(DownloadSources(listed: url).urls == [url])
    }

    @Test func theListedAddressIsUsedWhenItWorks() async throws {
        let server = StubHTTP(), file = file()
        server.register(host: "github.com", Self.answer(Self.pack))
        try await download(from: server, to: file)
        #expect(try Data(contentsOf: file) == Self.pack)
        #expect(server.requests(host: "allinoneime.com").isEmpty)
    }

    @Test(arguments: [
        answer(Data(), failure: .cannotConnectToHost),
        answer(Data("gone".utf8), status: 404),
        answer(Data(repeating: 1, count: 4000)),
        answer(Data(repeating: 1, count: 9)),
        answer(pack.prefix(100), failure: .networkConnectionLost),
    ]) func aFailureGoesOnToTheSite(_ failure: StubURLProtocol.Response) async throws {
        let server = StubHTTP(), file = file()
        server.register(host: "github.com", failure)
        server.register(host: "allinoneime.com", Self.answer(Self.pack))
        try await download(from: server, to: file)
        #expect(try Data(contentsOf: file) == Self.pack)
    }

    @Test func aHostThatHangsIsLeftForTheSite() async throws {
        let server = StubHTTP(), file = file()
        server.answers { request, _ in request.url?.host == "github.com" }
        server.register(host: "allinoneime.com", Self.answer(Self.pack))
        try await download(from: server, to: file)
        #expect(try Data(contentsOf: file) == Self.pack)
    }

    private func serverThatStopsHalfway() -> StubHTTP {
        let server = StubHTTP()
        server.answers { request, loading in
            guard request.url?.host == "github.com", let url = request.url,
                  let head = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [:])
            else { return false }
            loading.client?.urlProtocol(loading, didReceive: head, cacheStoragePolicy: .notAllowed)
            loading.client?.urlProtocol(loading, didLoad: Self.pack.prefix(1500))
            return true
        }
        server.register(host: "allinoneime.com", Self.answer(Self.pack))
        return server
    }

    @Test func aHostThatStopsHalfwayIsLeftForTheSite() async throws {
        let file = file()
        try await download(from: serverThatStopsHalfway(), to: file)
        #expect(try Data(contentsOf: file) == Self.pack)
    }

    @Test func theFirstWindowCountsFromTheStart() async throws {
        let file = file(), start = ContinuousClock.now
        let pace = DownloadPace(firstBytes: 3, window: 4, bytesPerSecond: 1000)
        try await download(from: serverThatStopsHalfway(), to: file, pace: pace)
        #expect(try Data(contentsOf: file) == Self.pack)
        #expect((.seconds(3.5)...(.seconds(6.5))).contains(ContinuousClock.now - start))
    }

    @Test func aSlowLineStillGetsTheFile() async throws {
        let server = StubHTTP(), file = file()
        server.answers { request, loading in
            guard request.url?.host == "allinoneime.com" else { return true }
            nonisolated(unsafe) let late = loading
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.8) { late.load(Self.answer(Self.pack)) }
            return true
        }
        try await download(from: server, to: file)
        #expect(try Data(contentsOf: file) == Self.pack)
        #expect(server.requests(host: "allinoneime.com").isEmpty)
    }

    @Test func theOneThatSentMoreBytesIsWaitedForFirst() async throws {
        let server = StubHTTP(), file = file(), size = 200_000
        let whole = Data((0..<size).map { UInt8($0 % 251) })
        let asked = Locked(initialState: [String]())
        server.answers { request, loading in
            guard let url = request.url, let host = url.host,
                  let head = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [:])
            else { return false }
            let turn = asked.withLock { $0.append(host); return $0.count }
            guard turn < 3 else {
                loading.load(Self.answer(whole))
                return true
            }
            loading.client?.urlProtocol(loading, didReceive: head, cacheStoragePolicy: .notAllowed)
            for piece in host == "github.com" ? [100, 1500] : [200] {
                loading.client?.urlProtocol(loading, didLoad: whole.prefix(piece))
            }
            return true
        }
        try await DownloadSources(listed: Self.listed, pace: DownloadPace(firstBytes: 0.3, window: 0.6, bytesPerSecond: 100_000)).download(
            to: file, expectedSize: Int64(size), configuration: server.session().configuration, allowsLocalHTTP: false,
            check: { guard $0 == PluginLibrary.sha256(whole) else { throw LanguagePackError.hashMismatch } }, progress: { _ in })
        #expect(asked.withLock { $0 } == ["github.com", "allinoneime.com", "github.com"])
    }

    @Test func whenBothFailTheListedAddressIsNamed() async throws {
        let server = StubHTTP()
        server.register(host: "github.com", Self.answer(Data(), failure: .cannotConnectToHost))
        server.register(host: "allinoneime.com", Self.answer(Data(), status: 404))
        await #expect(throws: LanguagePackError.unreachable("github.com")) { try await download(from: server, to: file()) }
    }

    @Test func stoppingEndsItWithoutAnotherAddress() async throws {
        let server = StubHTTP(), file = file()
        server.answers { request, _ in request.url?.host == "github.com" }
        server.register(host: "allinoneime.com", Self.answer(Self.pack))
        let patient = DownloadPace(firstBytes: 30, window: 30, bytesPerSecond: 1)
        let task = Task { try await download(from: server, to: file, pace: patient) }
        try await Task.sleep(nanoseconds: 200_000_000)
        task.cancel()
        await #expect(throws: LanguagePackError.cancelled) { try await task.value }
        #expect(server.requests(host: "allinoneime.com").isEmpty)
    }
}
