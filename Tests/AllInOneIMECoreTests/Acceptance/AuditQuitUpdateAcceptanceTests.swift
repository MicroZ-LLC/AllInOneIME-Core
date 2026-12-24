import AllInOneIMETestSupport
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Glibc)
import Glibc
#endif
import Testing
@testable import AllInOneIMECore

enum AuditDeadline {
    static func result<T: Sendable>(of task: Task<T, any Error>, within seconds: TimeInterval) async -> Result<T, any Error>? {
        let ended = Locked<Result<T, any Error>?>(initialState: nil)
        Task {
            let result = await task.result
            ended.withLock { $0 = result }
        }
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if let result = ended.withLock({ $0 }) { return result }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return ended.withLock { $0 }
    }
}

struct AuditLanguagePackCancelAcceptanceTests {
    struct LongTar: ProcessLauncher {
        let executable: URL
        let loseExit: Bool
        let base = FoundationProcessLauncher()
        var canLaunch: Bool { base.canLaunch }
        var environment: [String: String] {
            var environment = base.environment
            environment["ALLINONEIME_TAR_TIMEOUT"] = String(Timing.longSleep)
            return environment
        }
        var loginEnvironment: [String: String] { base.loginEnvironment }
        func isRunnable(_ program: URL) -> Bool { base.isRunnable(program) }
        func launch(_ spec: LaunchSpec) throws -> any LaunchedProcess {
            var redirected = spec
            redirected.executable = executable
            if loseExit { redirected.onExit = nil }
            return try base.launch(redirected)
        }
    }

    #if !os(Windows)
    @Test(.timeLimit(.minutes(4)), arguments: [false, true])
    func cancellingTheInstallStopsTarAndEndsTheUnpackAtOnce(loseExit: Bool) async throws {
        let directory = TestScratch.temporary("audit-tar-cancel-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let pidFile = directory.appendingPathComponent("tar.pid")
        defer {
            if let pid = Self.pid(in: pidFile) { kill(pid, SIGKILL) }
            try? FileManager.default.removeItem(at: directory)
        }
        let tar = directory.appendingPathComponent("tar")
        let script = """
            #!/bin/sh
            echo $$ > '\(pidFile.path)'
            exec sleep \(Timing.longSleep)
            """
        try Data(script.utf8).write(to: tar)
        try RunnableFile.make(tar, permissions: 0o700)
        let platform = Platform(processes: LongTar(executable: tar, loseExit: loseExit))
        let archive = directory.appendingPathComponent("pack.tar.xz")
        let unpacked = directory.appendingPathComponent("data", isDirectory: true)
        try FileManager.default.createDirectory(at: unpacked, withIntermediateDirectories: true)

        let install = Task {
            try await Platform.$override.withValue(platform) {
                try await LanguagePackLibrary.unpackUnlessCancelled(archive, into: unpacked)
            }
        }
        _ = await Timing.eventually { Self.pid(in: pidFile) != nil }
        let pid = try #require(Self.pid(in: pidFile), "the fake tar started")
        install.cancel()

        let result = await AuditDeadline.result(of: install, within: Self.endsWellBeforeTar)
        switch result {
        case nil: Issue.record("the unpack hadn't ended \(Int(Self.endsWellBeforeTar)) s after the install was cancelled")
        case .success: Issue.record("a cancelled install's unpack ended as if it had finished, not with .cancelled")
        case let .failure(error): #expect(error as? LanguagePackError == .cancelled, "\(error)")
        }
        #expect(await Timing.eventually { kill(pid, 0) != 0 }, "tar (pid \(pid)) still runs after the install was cancelled")
    }
    #endif

    static let endsWellBeforeTar: TimeInterval = 15

    static func pid(in file: URL) -> Int32? {
        (try? String(contentsOf: file, encoding: .utf8)).flatMap { Int32($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }
}

final class AuditTrickleProtocol: URLProtocol, @unchecked Sendable {
    enum Answer: Sendable {
        case whole(Data)
        case trickle(Locked<Int>)
    }

    private static let answers = Locked(initialState: [String: Answer]())
    private let isStopped = Locked(initialState: false)

    static func serve(_ url: String, _ answer: Answer) {
        answers.withLock { $0[url] = answer }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        let answer = Self.answers.withLock { $0[url.absoluteString] }
        #if canImport(Darwin)
        let stub = self
        #else
        nonisolated(unsafe) let stub = self
        #endif
        Thread { stub.play(answer, url: url) }.start()
    }

    private func play(_ answer: Answer?, url: URL) {
        guard let response = HTTPURLResponse(url: url, statusCode: answer == nil ? 404 : 200, httpVersion: "HTTP/1.1",
                                             headerFields: ["Content-Type": "application/json"]) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        switch answer {
        case let .whole(data):
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        case let .trickle(sent):
            let end = Date().addingTimeInterval(120)
            while Date() < end {
                Thread.sleep(forTimeInterval: 0.2)
                if isStopped.withLock({ $0 }) { return }
                client?.urlProtocol(self, didLoad: Data(" ".utf8))
                sent.withLock { $0 += 1 }
            }
            client?.urlProtocolDidFinishLoading(self)
        case nil:
            client?.urlProtocol(self, didLoad: Data("Not Found".utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {
        isStopped.withLock { $0 = true }
    }
}

struct AuditUpdateManifestTimeoutAcceptanceTests {
    func updater(_ base: String) throws -> Updater {
        let configuration = Updater.makeConfiguration()
        configuration.protocolClasses = [AuditTrickleProtocol.self] + (configuration.protocolClasses ?? [])
        var updater = Updater(manifestURL: try #require(URL(string: base + "update.json")), configuration: configuration,
                              currentVersion: "0.7.7", allowsLocalHTTP: true)
        updater.manifestTimeout = 1
        return updater
    }

    static let givesUpWithin: TimeInterval = 60

    func expectFailsWithinTheManifestTimeout(_ updater: Updater, _ what: String, sent: Locked<Int>) async {
        let started = Date()
        let check = Task { _ = try await updater.fetchManifest() }
        let result = await AuditDeadline.result(of: check, within: Self.givesUpWithin)
        let waited = Date().timeIntervalSince(started)
        switch result {
        case nil:
            check.cancel()
            Issue.record("the update check still waited for \(what) after \(Int(Self.givesUpWithin)) s, with manifestTimeout = 1")
        case .success:
            Issue.record("a \(what) that never ended was taken as complete")
        case let .failure(error):
            #expect(error as? UpdateError == .unreachable("127.0.0.1"), "\(error)")
            #expect(sent.withLock { $0 } >= 2, "the check never received a trickle from \(what)")
            #expect(waited >= 0.9, "the check gave up on \(what) before manifestTimeout = 1")
        }
    }

    @Test(.timeLimit(.minutes(3)))
    func aManifestThatTricklesInFailsWithinManifestTimeout() async throws {
        let base = "http://127.0.0.1/audit-trickle-\(UUID().uuidString.prefix(8).lowercased())/"
        let sent = Locked(initialState: 0)
        AuditTrickleProtocol.serve(base + "update.json", .trickle(sent))
        AuditTrickleProtocol.serve(base + "update.json.sig", .whole(Data("c2lnbmF0dXJl".utf8)))
        await expectFailsWithinTheManifestTimeout(try updater(base), "the manifest", sent: sent)
    }

    @Test(.timeLimit(.minutes(3)))
    func aSignatureThatTricklesInFailsWithinManifestTimeout() async throws {
        let base = "http://127.0.0.1/audit-trickle-\(UUID().uuidString.prefix(8).lowercased())/"
        AuditTrickleProtocol.serve(base + "update.json", .whole(Data(#"{"schema":1}"#.utf8)))
        let sent = Locked(initialState: 0)
        AuditTrickleProtocol.serve(base + "update.json.sig", .trickle(sent))
        await expectFailsWithinTheManifestTimeout(try updater(base), "the signature", sent: sent)
    }
}

struct AuditScreenshotThumbnailDeadlineAcceptanceTests {
    final class SlowThumbnails: TextRecognizer, @unchecked Sendable {
        private let gate = DispatchSemaphore(value: 0)

        func recognize(image: Data, languages: [String]) async throws -> [RecognizedLine] {
            [RecognizedLine(text: "See you at noon", box: CGRect(x: 0.05, y: 0.1, width: 0.5, height: 0.05), confidence: 0.9)]
        }

        func downscaled(_ image: Data, longSide: Int) -> PromptImage? {
            gate.wait()
            return nil
        }

        func release() {
            gate.signal()
            gate.signal()
        }
    }

    static let givesUpWellBeforeTheUsualTimeout: TimeInterval = ScreenText.timeout - 5

    @Test(.timeLimit(.minutes(1)))
    func aSlowThumbnailEndsTheReadAtItsTimeout() async {
        let recognizer = SlowThumbnails()
        defer { recognizer.release() }
        let read = Task {
            _ = try await ScreenText.recognizeWithImage(Data([0x89, 0x50, 0x4E, 0x47]), with: recognizer, languages: ["en-US"],
                                                        timeout: 1)
        }
        let result = await AuditDeadline.result(of: read, within: Self.givesUpWellBeforeTheUsualTimeout)
        switch result {
        case nil:
            Issue.record("the screenshot was still being read \(Int(Self.givesUpWellBeforeTheUsualTimeout)) s after it started, with timeout = 1")
        case .success: Issue.record("the read ended without a timeout, its thumbnail never made")
        case let .failure(error): #expect(error as? ScreenText.Problem == .timedOut, "\(error)")
        }
    }
}
