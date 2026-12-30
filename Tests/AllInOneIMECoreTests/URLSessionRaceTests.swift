import AllInOneIMETestSupport
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore

private final class RaceStub: URLProtocol, @unchecked Sendable {
    static let body = "0123456789"

    private let lock = NSRecursiveLock()
    private var isStopped = false

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    static func request(_ index: Int, fails: Bool = false) -> URLRequest {
        let mode = index / 2 % 2 == 0 ? "inline" : "thread"
        let end = fails ? "fail" : "finish"
        return URLRequest(url: URL(string: "https://race.test/\(mode)/\(end)/\(index)")!, timeoutInterval: 30)
    }

    static func configuration() -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RaceStub.self]
        return configuration
    }

    override func startLoading() {
        guard let url = request.url else { return }
        let parts = url.pathComponents
        let fails = parts.contains("fail")
        guard parts.contains("thread") else { return play(url, fails: fails) }
        #if canImport(Darwin)
        let stub = self
        #else
        nonisolated(unsafe) let stub = self
        #endif
        DispatchQueue.global().async { stub.play(url, fails: fails) }
    }

    private func play(_ url: URL, fails: Bool) {
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Length": "\(Self.body.utf8.count)"])!
        unlessStopped { client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed) }
        unlessStopped { client?.urlProtocol(self, didLoad: Data(Self.body.utf8)) }
        unlessStopped {
            if fails {
                client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
            } else {
                client?.urlProtocolDidFinishLoading(self)
            }
        }
    }

    private func unlessStopped(_ tell: () -> Void) {
        lock.withLock { if !isStopped { tell() } }
    }

    override func stopLoading() {
        lock.withLock { isStopped = true }
    }
}

private final class RedirectingServer: Sendable {
    let url: URL
    private let state = Locked(initialState: (requests: 0, stopped: false))

    var requests: Int { state.withLock { $0.requests } }

    init() throws {
        #if canImport(Darwin)
        let kind = SOCK_STREAM
        #else
        let kind = Int32(SOCK_STREAM.rawValue)
        #endif
        let listener = socket(AF_INET, kind, 0)
        guard listener >= 0 else { throw POSIXError(.EMFILE) }
        var address = sockaddr_in()
        #if canImport(Darwin)
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        #endif
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let listening = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(listener, $0, length) == 0 && listen(listener, 4) == 0 && getsockname(listener, $0, &length) == 0
            }
        }
        guard listening, let url = URL(string: "http://127.0.0.1:\(UInt16(bigEndian: address.sin_port))/start") else {
            close(listener)
            throw POSIXError(.EADDRNOTAVAIL)
        }
        self.url = url
        Thread.detachNewThread { [self] in serve(listener) }
    }

    func stop() { state.withLock { $0.stopped = true } }

    private func serve(_ listener: Int32) {
        defer { close(listener) }
        while !state.withLock({ $0.stopped }) {
            var waiting = pollfd(fd: listener, events: Int16(POLLIN), revents: 0)
            guard poll(&waiting, 1, 50) > 0 else { continue }
            let connection = accept(listener, nil, nil)
            guard connection >= 0 else { continue }
            answer(connection)
            close(connection)
        }
    }

    private func answer(_ connection: Int32) {
        var wait = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(connection, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        #if canImport(Darwin)
        var on: Int32 = 1
        setsockopt(connection, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        let flags: Int32 = 0
        #else
        let flags = Int32(MSG_NOSIGNAL)
        #endif
        var received = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while received.range(of: Data("\r\n\r\n".utf8)) == nil {
            let count = recv(connection, &buffer, buffer.count, 0)
            guard count > 0 else { return }
            received.append(contentsOf: buffer[0..<count])
        }
        state.withLock { $0.requests += 1 }
        let redirects = String(decoding: received, as: UTF8.self).hasPrefix("GET /start ")
        let status = redirects ? "302 Found\r\nLocation: /elsewhere" : "200 OK"
        let response = "HTTP/1.1 \(status)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        _ = Array(response.utf8).withUnsafeBytes { send(connection, $0.baseAddress, $0.count, flags) }
    }
}

@Suite(.serialized)
struct URLSessionRaceTests {
    static let width = 24

    @Test func aStreamCancelledAroundItsFinishDoesntCrash() async {
        await #expect(processExitsWith: .success) {
            await Self.cancelledStreams(fails: false)
        }
    }

    @Test func aStreamDroppedAroundItsFinishDoesntCrash() async {
        await #expect(processExitsWith: .success) {
            await Self.droppedBodies()
        }
    }

    @Test func aStreamCancelledAsItFailsDoesntCrash() async {
        await #expect(processExitsWith: .success) {
            await Self.cancelledStreams(fails: true)
        }
    }

    @Test func aPreparedRequestDroppedDoesntCrash() async {
        await #expect(processExitsWith: .success) {
            await Self.droppedPrepared()
        }
    }

    @Test func aDownloadCancelledAsItFinishesDoesntCrash() async {
        await #expect(processExitsWith: .success) {
            try await Self.cancelledDownloads()
        }
    }

    @Test func pluginIndexFetchesOnASharedSessionCancelledAsTheyFinishDontCrash() async {
        await #expect(processExitsWith: .success) {
            await Self.cancelledPluginIndexFetches()
        }
    }

    @Test func signedIndexFetchesOnSessionsOfTheirOwnCancelledAsTheyFinishDontCrash() async {
        await #expect(processExitsWith: .success) {
            await Self.cancelledSignedIndexFetches()
        }
    }

    @Test(arguments: [0, 2])
    func theWholeBodyComesWithItsResponse(index: Int) async throws {
        let session = URLSession(configuration: RaceStub.configuration())
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await Self.load(RaceStub.request(index), session: session)
        #expect(data == Data(RaceStub.body.utf8))
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        #expect(response.url == RaceStub.request(index).url)
    }

    @Test(arguments: [0, 2])
    func aFailingLoadThrowsItsFailure(index: Int) async {
        let session = URLSession(configuration: RaceStub.configuration())
        defer { session.finishTasksAndInvalidate() }
        do {
            let (data, _) = try await Self.load(RaceStub.request(index, fails: true), session: session)
            Issue.record("a failed load returned \(data.count) bytes")
        } catch {
            #expect((error as? URLError)?.code == .networkConnectionLost, "\(error)")
        }
    }

    @Test func aRefusedRedirectComesBackAsItsOwnResponse() async throws {
        let server = try RedirectingServer()
        defer { server.stop() }
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let request = URLRequest(url: server.url, timeoutInterval: 10)
        let (_, response) = try await Self.load(request, session: session, redirect: { _ in nil })
        let http = try #require(response as? HTTPURLResponse)
        #expect(http.statusCode == 302)
        #expect(http.url == server.url)
        #expect(server.requests == 1)
    }

    static func load(_ request: URLRequest, session: URLSession,
                     redirect: (@Sendable (URLRequest) -> URLRequest?)? = nil) async throws -> (Data, URLResponse) {
        let (body, response) = try await HTTPStream.bytes(for: request, session: session, redirect: redirect)
        var data = Data()
        for try await byte in body { data.append(byte) }
        return (data, response)
    }

    static func cancelledStreams(fails: Bool) async {
        let session = URLSession(configuration: RaceStub.configuration())
        await run(3000) { index in
            let reading = Task {
                let (body, _) = try await HTTPStream.bytes(for: RaceStub.request(index, fails: fails), session: session)
                var count = 0
                for try await _ in body { count += 1 }
                return count
            }
            await pause(index)
            reading.cancel()
            guard let count = try? await reading.value else { return }
            require(!fails, "a failed stream ended without an error")
            require(count == RaceStub.body.utf8.count, "a stream ended short without an error: \(count) bytes")
        }
    }

    static func droppedBodies() async {
        let session = URLSession(configuration: RaceStub.configuration())
        await run(3000) { index in
            do {
                let (body, _) = try await HTTPStream.bytes(for: RaceStub.request(index), session: session)
                await pause(index / 2)
                if index % 2 == 0 { return }
                var bytes = body.makeAsyncIterator()
                _ = try await bytes.next()
                await pause(index / 3)
            } catch {
                require(false, "a stream that was only dropped failed: \(error)")
            }
        }
    }

    static func droppedPrepared() async {
        let session = URLSession(configuration: RaceStub.configuration())
        await run(4000) { index in
            let prepared = HTTPStream.prepare(RaceStub.request(index), session: session)
            if index % 2 == 1 { prepared.start() }
            if index % 8 >= 4 { await pause(index / 8) }
        }
    }

    static func cancelledDownloads() async throws {
        let folder = TestScratch.temporary("race-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let hash = PluginLibrary.sha256(Data(RaceStub.body.utf8))
        await run(2000) { index in
            let file = folder.appendingPathComponent("\(index)")
            let downloading = Task {
                try await Download.run(RaceStub.request(index).url!, to: file, size: .exactly(Int64(RaceStub.body.utf8.count)),
                                       configuration: RaceStub.configuration(), allowsLocalHTTP: false, progress: { _ in })
            }
            await pause(index)
            downloading.cancel()
            if let got = try? await downloading.value { require(got == hash, "a download ended with a wrong hash") }
            try? FileManager.default.removeItem(at: file)
        }
        try? FileManager.default.removeItem(at: folder)
    }

    static func cancelledPluginIndexFetches() async {
        let session = URLSession(configuration: RaceStub.configuration())
        await run(2500) { index in
            let library = PluginLibrary(baseURL: RaceStub.request(index, fails: index % 10 >= 8).url!, session: session)
            let loading = Task { try await library.fetchIndex() }
            await pause(index)
            loading.cancel()
            if (try? await loading.value) != nil { require(false, "an unsigned plugin index was accepted") }
        }
    }

    static func cancelledSignedIndexFetches() async {
        await run(2000) { index in
            let signed = SignedIndex<LanguagePackIndex>(name: "index.json", schema: 1, baseURL: RaceStub.request(index).url!,
                                                        configuration: RaceStub.configuration(), allowsLocalHTTP: false)
            let loading = Task { try await signed.fetch(publicKey: PluginLibrary.publicKey) }
            await pause(index)
            loading.cancel()
            if (try? await loading.value) != nil { require(false, "an unsigned index was accepted") }
        }
    }

    static func run(_ count: Int, _ body: @escaping @Sendable (Int) async -> Void) async {
        Thread {
            Thread.sleep(forTimeInterval: 60)
            require(false, "a request never answered")
        }.start()
        await withTaskGroup(of: Void.self) { group in
            for index in 0..<count {
                if index >= width { _ = await group.next() }
                group.addTask { await body(index) }
            }
        }
        try? await Task.sleep(nanoseconds: 500_000_000)
    }

    static func pause(_ index: Int) async {
        switch index % 3 {
        case 0:
            for _ in 0..<(index / 3 % 12) { await Task.yield() }
        case 1:
            block(microseconds: index / 3 % 40)
        default:
            try? await Task.sleep(nanoseconds: UInt64(index / 3 % 200) * 1000)
        }
    }

    static func block(microseconds: Int) {
        Thread.sleep(forTimeInterval: Double(microseconds) / 1_000_000)
    }

    static func require(_ holds: Bool, _ what: @autoclosure () -> String) {
        guard !holds else { return }
        FileHandle.standardError.write(Data("URLSessionRaceTests: \(what())\n".utf8))
        exit(EXIT_FAILURE)
    }
}
