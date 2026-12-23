import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

enum PackSwitchCall: String, Sendable {
    case index, archive, unpacked, room, config, quiet, types, swap, swapped, reload

    var isInTheDiary: Bool { ![.unpacked, .room, .swapped].contains(self) }
}

final class PackSwitchRecorder: Sendable {
    private struct State {
        var diary: [String] = []
        var counts: [PackSwitchCall: Int] = [:]
        var actions: [PackSwitchCall: [Int: @Sendable () throws -> Void]] = [:]
        var watcher: (@Sendable (PackSwitchCall, String) -> Void)?
        var waits: Set<Int> = []
        var answers: [Bool] = []
        var typing: Set<String>?
        var config: Config? = .fresh
        var free: @Sendable () -> Int64? = { nil }
        var foldersAsked: [Bool] = []
    }

    private let state = Locked(initialState: State())
    private let live: @Sendable () -> String

    init(live: @escaping @Sendable () -> String) { self.live = live }

    var diary: [String] { state.withLock { $0.diary } }
    var diaryWithoutSwaps: [String] { diary.filter { $0 != PackSwitchCall.swap.rawValue } }
    var roomWasAskedOfFoldersThatExist: [Bool] { state.withLock { $0.foldersAsked } }

    func count(_ call: PackSwitchCall) -> Int { state.withLock { $0.counts[call] ?? 0 } }

    func on(_ call: PackSwitchCall, _ nth: Int = 1, _ action: @escaping @Sendable () throws -> Void) {
        state.withLock { $0.actions[call, default: [:]][nth] = action }
    }

    func waits(_ nth: Int = 1, _ meanwhile: @escaping @Sendable () throws -> Void = {}) {
        state.withLock { _ = $0.waits.insert(nth) }
        on(.quiet, nth, meanwhile)
    }

    func answers(_ answers: Bool...) { self.answers(answers) }

    func answers(_ answers: [Bool]) { state.withLock { $0.answers = answers } }

    func types(only versions: String...) { types(only: versions) }

    func types(only versions: [String]) { state.withLock { $0.typing = Set(versions) } }

    func settings(_ config: Config?) { state.withLock { $0.config = config } }

    func free(_ bytes: @escaping @Sendable () -> Int64?) { state.withLock { $0.free = bytes } }

    func watch(_ watcher: (@Sendable (PackSwitchCall, String) -> Void)?) { state.withLock { $0.watcher = watcher } }

    func startAgain() {
        state.withLock { state in
            let (config, free) = (state.config, state.free)
            state = State()
            (state.config, state.free) = (config, free)
        }
    }

    @discardableResult
    func step(_ call: PackSwitchCall, _ detail: String = "") throws -> Int {
        let line = detail.isEmpty ? call.rawValue : "\(call.rawValue) \(detail)"
        let (nth, action, watcher) = state.withLock { state in
            let nth = (state.counts[call] ?? 0) + 1
            state.counts[call] = nth
            if call.isInTheDiary { state.diary.append(line) }
            return (nth, state.actions[call]?[nth], state.watcher)
        }
        watcher?(call, line)
        try action?()
        return nth
    }

    func note(_ call: PackSwitchCall, _ detail: String = "") {
        do { try step(call, detail) } catch { Issue.record(error, "while the app was asked: \(call.rawValue)") }
    }

    func app(trial: Bool = true) -> LanguagePackShell {
        let types: @Sendable () async -> Bool = { [self] in
            let version = live()
            note(.types, version)
            return state.withLock { state in
                if let typing = state.typing { return typing.contains(version) }
                return state.answers.isEmpty ? true : state.answers.removeFirst()
            }
        }
        return LanguagePackShell(config: { [self] in
            note(.config)
            return state.withLock { $0.config }
        }, untilQuiet: { [self] in
            let nth = try step(.quiet)
            return state.withLock { $0.waits.contains(nth) }
        }, types: trial ? types : nil, reload: { [self] in
            note(.reload, live())
        }, freeBytes: { [self] folder in
            let exists = FileManager.default.fileExists(atPath: folder.path)
            state.withLock { $0.foldersAsked.append(exists) }
            note(.room)
            return state.withLock { $0.free }()
        })
    }
}

final class PackSwitchServer: URLProtocol, @unchecked Sendable {
    typealias Gate = CommandTestRunStopsTests.Gate

    private struct Host {
        var files: [String: Data] = [:]
        var held: [String: Gate] = [:]
        var asked: (@Sendable (URL) -> Void)?
    }

    private static let hosts = Locked<[String: Host]>(initialState: [:])

    static func serve(_ url: String, _ body: Data) {
        hosts.withLock { $0[URL(string: url)?.host ?? "", default: Host()].files[url] = body }
    }

    static func holdTheNextAnswer(of url: String, until gate: Gate) {
        hosts.withLock { $0[URL(string: url)?.host ?? "", default: Host()].held[url] = gate }
    }

    static func whenAsked(host: String, _ asked: @escaping @Sendable (URL) -> Void) {
        hosts.withLock { $0[host, default: Host()].asked = asked }
    }

    static func forget(host: String) { _ = hosts.withLock { $0.removeValue(forKey: host) } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let host = url.host else { return }
        let gate = Self.hosts.withLock { $0[host]?.held.removeValue(forKey: url.absoluteString) }
        Self.hosts.withLock { $0[host]?.asked }?(url)
        guard let gate else { return answer(url, of: host) }
        #if canImport(Darwin)
        let server = self
        #else
        nonisolated(unsafe) let server = self
        #endif
        let whenLetGo: @Sendable () async -> Void = {
            await gate.wait()
            server.answer(url, of: host)
        }
        Task { await whenLetGo() }
    }

    private func answer(_ url: URL, of host: String) {
        let body = Self.hosts.withLock { $0[host]?.files[url.absoluteString] }
        if let response = HTTPURLResponse(url: url, statusCode: body == nil ? 404 : 200, httpVersion: "HTTP/1.1", headerFields: [:]) {
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        }
        client?.urlProtocol(self, didLoad: body ?? Data("Not Found".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

struct PackSwitchFiles: FileOps {
    let recorder: PackSwitchRecorder
    let system = SystemFileOps()

    func swap(_ source: URL, into destination: URL, exists: Bool) throws {
        try recorder.step(.swap)
        try system.swap(source, into: destination, exists: exists)
        try recorder.step(.swapped)
    }

    func recoverInterruptedSwaps(in folder: URL) { system.recoverInterruptedSwaps(in: folder) }
    func writePrivate(_ data: Data, to url: URL, stagingIn staging: URL?) throws { try system.writePrivate(data, to: url, stagingIn: staging) }
    func modificationDate(atPath path: String) -> Date? { system.modificationDate(atPath: path) }
    func trash(_ url: URL) throws { try system.trash(url) }
    func isQuarantined(_ url: URL) -> Bool { system.isQuarantined(url) }
}

struct PackSwitchTar: ProcessLauncher {
    let recorder: PackSwitchRecorder
    let system = Platform.systemProcesses

    var canLaunch: Bool { system.canLaunch }
    var environment: [String: String] { system.environment }
    var loginEnvironment: [String: String] { system.loginEnvironment }
    func isRunnable(_ program: URL) -> Bool { system.isRunnable(program) }

    func launch(_ spec: LaunchSpec) throws -> any LaunchedProcess {
        var spec = spec
        let ended = spec.onExit
        spec.onExit = { [recorder] process in
            recorder.note(.unpacked)
            ended?(process)
        }
        #if os(Linux)
        spec.arguments = spec.arguments.filter { !$0.hasPrefix("--") }.map { $0 == "-J" ? "-z" : $0 }
        #endif
        return try system.launch(spec)
    }

    static func archive(of folder: URL) throws -> Data {
        let archive = folder.appendingPathExtension("archive")
        #if os(Linux)
        let packs = "-czf"
        #else
        let packs = "-cJf"
        #endif
        let processes = Platform.systemProcesses
        let tar = try processes.launch(LaunchSpec(executable: LanguagePackLibrary.systemTar, arguments: ["-C", folder.path, packs, archive.path, "."],
                                                  environment: processes.environment.merging(["COPYFILE_DISABLE": "1"]) { $1 },
                                                  standardInput: .null, standardOutput: .null, standardError: .null))
        tar.waitUntilExit()
        return try Data(contentsOf: archive)
    }
}
