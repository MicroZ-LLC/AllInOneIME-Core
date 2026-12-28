import AllInOneIMETestSupport
import CryptoKit
import Foundation
import Testing
@testable import AllInOneIMECore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum FallbackKind: String, CaseIterable, Sendable {
    case languagePack, codingPack, update

    var fileName: String {
        switch self {
        case .languagePack: return "zh-pinyin-9.1.0.tar.xz"
        case .codingPack: return "coding-swift-9.1.0.json"
        case .update: return "AllInOneIME-9.1.0-update.zip"
        }
    }

    var listed: String {
        let folder: String
        switch self {
        case .languagePack: folder = "AllInOneIME-languages/releases/download/zh-pinyin-9.1.0"
        case .codingPack: folder = "AllInOneIME/releases/download/coding-9.1.0"
        case .update: folder = "AllInOneIME-releases/releases/download/v9.1.0"
        }
        return "https://github.com/MicroZ-LLC/\(folder)/\(fileName)"
    }

    var onSite: String { "https://allinoneime.com/download/\(fileName)" }

    var file: Data {
        switch self {
        case .languagePack, .update: return Data((0..<4000).map { UInt8($0 % 249) })
        case .codingPack:
            let keywords = (0..<300).map { "\"word\($0)\"" }.joined(separator: ",")
            return Data(#"{"language":"swift","title":"Swift","version":"9.1.0","keywords":[\#(keywords)],"snippets":[]}"#.utf8)
        }
    }
}

enum FallbackReply: Sendable {
    case file(Data)
    case status(Int)
    case refused
    case cutOff(Data)
    case silence
    case startsThenSilence(Data)
    case late(Data, after: TimeInterval)
    case drip(Data, piece: Int, every: TimeInterval)
}

final class FallbackNetwork: @unchecked Sendable {
    struct Asked: Sendable {
        var url: String
        var at: Date
    }

    static let github = "github.com"
    static let site = "allinoneime.com"

    private let server = StubHTTP()
    private let lock = NSLock()
    private var replies: [String: [FallbackReply]] = [:]
    private var log: [Asked] = []

    init() {
        server.answers { [weak self] request, loading in
            self?.play(self?.next(request) ?? .refused, on: loading)
            return true
        }
    }

    var configuration: URLSessionConfiguration { server.session().configuration }

    func set(_ host: String, _ answers: FallbackReply...) { lock.withLock { replies[host] = answers } }

    func asked(_ host: String) -> [Asked] { lock.withLock { log.filter { URL(string: $0.url)?.host == host } } }

    var downloads: [String] {
        lock.withLock { log.map(\.url).filter { $0.contains("github.com") || $0.contains("allinoneime.com") } }
    }

    private func next(_ request: URLRequest) -> FallbackReply {
        lock.withLock {
            let host = request.url?.host ?? ""
            log.append(Asked(url: request.url?.absoluteString ?? "", at: Date()))
            guard let reply = replies[host]?.first else { return .refused }
            if let count = replies[host]?.count, count > 1 { replies[host]?.removeFirst() }
            return reply
        }
    }

    private func play(_ reply: FallbackReply, on loading: StubURLProtocol) {
        switch reply {
        case let .file(data): loading.load(Self.whole(data))
        case let .status(status): loading.load(.init(status: status, headers: [:], chunks: [Data("no".utf8)], failure: nil))
        case .refused: loading.load(.init(status: 0, headers: [:], chunks: [], failure: .cannotConnectToHost))
        case let .cutOff(data): loading.load(.init(status: 200, headers: [:], chunks: [data], failure: .networkConnectionLost))
        case .silence: return
        case let .startsThenSilence(data): Self.open(loading, data)
        case let .late(data, seconds):
            nonisolated(unsafe) let late = loading
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { late.load(Self.whole(data)) }
        case let .drip(data, piece, every):
            Self.open(loading, Data())
            Self.drip(data, piece: piece, every: every, on: loading)
        }
    }

    private static func whole(_ data: Data) -> StubURLProtocol.Response {
        .init(status: 200, headers: [:], chunks: [data], failure: nil)
    }

    private static func open(_ loading: StubURLProtocol, _ data: Data) {
        guard let url = loading.request.url,
              let head = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [:])
        else { return }
        loading.client?.urlProtocol(loading, didReceive: head, cacheStoragePolicy: .notAllowed)
        if !data.isEmpty { loading.client?.urlProtocol(loading, didLoad: data) }
    }

    private static func drip(_ data: Data, piece: Int, every: TimeInterval, on loading: StubURLProtocol) {
        nonisolated(unsafe) let slow = loading
        DispatchQueue.global().asyncAfter(deadline: .now() + every) {
            guard slow.isOpen else { return }
            guard !data.isEmpty else {
                slow.client?.urlProtocolDidFinishLoading(slow)
                return
            }
            slow.client?.urlProtocol(slow, didLoad: Data(data.prefix(piece)))
            drip(Data(data.dropFirst(piece)), piece: piece, every: every, on: slow)
        }
    }
}

final class FallbackProgress: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Double] = []
    func add(_ value: Double) { lock.withLock { values.append(value) } }
    var all: [Double] { lock.withLock { values } }
}

struct FallbackRig: Sendable {
    let network = FallbackNetwork()
    let kind: FallbackKind
    let address: String
    let progress = FallbackProgress()
    private let key = Curve25519.Signing.PrivateKey()
    private let root = TestScratch.temporary("fallback-\(UUID().uuidString)", isDirectory: true)

    init(_ kind: FallbackKind, at address: String? = nil) throws {
        self.kind = kind
        self.address = address ?? kind.listed
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        guard kind != .update else { return }
        let index = try signedList()
        let signature = try key.signature(for: index).base64EncodedString()
        network.set("lists.test", .file(index), .file(Data(signature.utf8)))
    }

    private var packs: URL { root.appendingPathComponent("packs", isDirectory: true) }
    private var updateFile: URL { root.appendingPathComponent("update.zip") }

    private var entry: [String: Any] {
        ["id": "zh-pinyin", "language": "swift", "title": "Swift", "version": "9.1.0", "url": address,
         "sha256": PluginLibrary.sha256(kind.file), "size": kind.file.count]
    }

    private func signedList() throws -> Data {
        try JSONSerialization.data(withJSONObject: ["schema": 1, "packs": [entry]])
    }

    private func manifest() throws -> UpdateManifest {
        let fields = entry.merging(["schema": 1, "build": "9", "minimumSystemVersion": "1.0"]) { $1 }
        return try JSONDecoder().decode(UpdateManifest.self, from: JSONSerialization.data(withJSONObject: fields))
    }

    func get() async throws {
        let lists = try #require(URL(string: "https://lists.test/"))
        let (progress, publicKey, configuration) = (progress, key.publicKey.rawRepresentation, network.configuration)
        switch kind {
        case .languagePack:
            var library = LanguagePackLibrary(
                baseURL: lists, publicKey: publicKey, configuration: configuration, appVersion: "9.0.0",
                store: LanguagePackStore(directory: packs))
            library.unpacker = { archive, folder, _ in try Self.unpack(archive, into: folder) }
            try await library.install(.chinesePinyin) { progress.add($0) }
        case .codingPack:
            let library = CodingPackLibrary(
                baseURL: lists, publicKey: publicKey, configuration: configuration, appVersion: "9.0.0",
                store: CodingPackStore(directory: packs))
            try await library.install(language: "swift") { progress.add($0) }
        case .update:
            let updater = Updater(
                manifestURL: lists, publicKey: publicKey, configuration: configuration, currentVersion: "9.0.0",
                systemVersion: "15.0.0")
            try await updater.download(try manifest(), to: updateFile) { progress.add($0) }
        }
    }

    private static func unpack(_ archive: URL, into folder: URL) throws {
        let build = folder.appendingPathComponent("build", isDirectory: true)
        try FileManager.default.createDirectory(at: build, withIntermediateDirectories: true)
        try Data(contentsOf: archive).write(to: build.appendingPathComponent("rime_ice.table.bin"))
        for name in ["default.yaml", "rime_ice.schema.yaml"] {
            try Data("x: 1".utf8).write(to: folder.appendingPathComponent(name))
        }
        try Data(#"{"id":"zh-pinyin","version":"9.1.0"}"#.utf8).write(to: folder.appendingPathComponent("pack.json"))
    }

    var hasTheSignedFile: Bool {
        switch kind {
        case .languagePack:
            let table = LanguagePackStore(directory: packs).folder(.chinesePinyin).appendingPathComponent("build/rime_ice.table.bin")
            return (try? Data(contentsOf: table)) == kind.file
        case .codingPack:
            return CodingPackStore(directory: packs).installed().contains { $0.language == "swift" && $0.version == "9.1.0" }
        case .update:
            return (try? Data(contentsOf: updateFile)) == kind.file
        }
    }

    var leftOnDisk: [String] {
        let all = FileManager.default.enumerator(atPath: root.path)?.compactMap { $0 as? String } ?? []
        return all.filter { $0 != "packs" }
    }

    func failure() async -> String? {
        do {
            try await get()
            return nil
        } catch {
            return "\((error as? LocalizedError)?.errorDescription ?? "no words for the user: \(error)")"
        }
    }

    func cleanUp() { try? FileManager.default.removeItem(at: root) }
}

struct DownloadFallbackAcceptanceTests {
    private static let github = FallbackNetwork.github
    private static let site = FallbackNetwork.site

    @Test(arguments: FallbackKind.allCases)
    func theListedAddressIsUsedAloneWhenItWorks(_ kind: FallbackKind) async throws {
        let rig = try FallbackRig(kind)
        defer { rig.cleanUp() }
        rig.network.set(Self.github, .file(kind.file))
        rig.network.set(Self.site, .file(kind.file))
        try await rig.get()
        #expect(rig.hasTheSignedFile)
        #expect(rig.network.downloads == [kind.listed])
        #expect(rig.progress.all.last == 1)
    }

    @Test(arguments: FallbackKind.allCases, ["refused", "404", "503", "wrong bytes", "too short", "too long", "cut off"])
    func aListedAddressThatFailsLeavesItToTheSite(_ kind: FallbackKind, _ fault: String) async throws {
        let rig = try FallbackRig(kind)
        defer { rig.cleanUp() }
        let wrong = Data(repeating: 7, count: kind.file.count)
        let replies: [String: FallbackReply] = [
            "refused": .refused, "404": .status(404), "503": .status(503), "wrong bytes": .file(wrong),
            "too short": .file(kind.file.prefix(100)), "too long": .file(kind.file + wrong), "cut off": .cutOff(kind.file.prefix(900)),
        ]
        rig.network.set(Self.github, try #require(replies[fault]))
        rig.network.set(Self.site, .file(kind.file))
        try await rig.get()
        #expect(rig.hasTheSignedFile)
        #expect(rig.network.downloads == [kind.listed, kind.onSite])
        #expect(rig.progress.all.last == 1 && rig.progress.all.allSatisfy { (0...1).contains($0) })
    }

    @Test(arguments: ["AllInOneIME", "AllInOneIME-releases", "AllInOneIME-languages"])
    func eachRepositorysReleaseFilesAreOnTheSite(_ repository: String) async throws {
        let rig = try FallbackRig(.languagePack, at: "https://github.com/MicroZ-LLC/\(repository)/releases/download/v9/a_b-9.1.tar.xz")
        defer { rig.cleanUp() }
        rig.network.set(Self.github, .refused)
        rig.network.set(Self.site, .file(rig.kind.file))
        try await rig.get()
        #expect(rig.hasTheSignedFile)
        #expect(rig.network.downloads.last == "https://allinoneime.com/download/a_b-9.1.tar.xz")
    }

    @Test(arguments: FallbackKind.allCases, [false, true])
    func anAddressThatSendsNothingIsLeftAfterAboutSixSeconds(_ kind: FallbackKind, _ answersFirst: Bool) async throws {
        let rig = try FallbackRig(kind)
        defer { rig.cleanUp() }
        rig.network.set(Self.github, answersFirst ? .startsThenSilence(Data()) : .silence)
        rig.network.set(Self.site, .file(kind.file))
        try await rig.get()
        #expect(rig.hasTheSignedFile)
        let left = try #require(rig.network.asked(Self.github).first?.at)
        let taken = try #require(rig.network.asked(Self.site).first?.at)
        #expect((4...15).contains(taken.timeIntervalSince(left)))
    }

    @Test(arguments: FallbackKind.allCases)
    func anAddressThatIsFarTooSlowIsLeft(_ kind: FallbackKind) async throws {
        let rig = try FallbackRig(kind)
        defer { rig.cleanUp() }
        rig.network.set(Self.github, .drip(kind.file, piece: 10, every: 1))
        rig.network.set(Self.site, .file(kind.file))
        try await rig.get()
        #expect(rig.hasTheSignedFile)
        #expect(rig.network.downloads == [kind.listed, kind.onSite])
    }

    @Test(arguments: FallbackKind.allCases)
    func aSlowConnectionStillEndsWithTheFile(_ kind: FallbackKind) async throws {
        let rig = try FallbackRig(kind)
        defer { rig.cleanUp() }
        rig.network.set(Self.github, .late(kind.file, after: 9))
        rig.network.set(Self.site, .refused)
        try await rig.get()
        #expect(rig.hasTheSignedFile)
    }

    @Test func aSiteThatStopsHalfwayDoesntLoseASlowButWorkingAddress() async throws {
        let network = FallbackNetwork(), kind = FallbackKind.update
        let file = TestScratch.temporary("fallback-\(UUID().uuidString)")
        network.set(Self.github, .drip(kind.file, piece: 200, every: 0.1))
        network.set(Self.site, .startsThenSilence(kind.file.prefix(3500)), .cutOff(kind.file.prefix(3500)))
        let url = try #require(URL(string: kind.listed))
        let pace = DownloadPace(firstBytes: 0.5, window: 0.5, bytesPerSecond: 100_000)
        try await DownloadSources(listed: url, pace: pace).download(
            to: file, expectedSize: Int64(kind.file.count), configuration: network.configuration, allowsLocalHTTP: false,
            check: { guard $0 == PluginLibrary.sha256(kind.file) else { throw LanguagePackError.hashMismatch } }, progress: { _ in })
        #expect(try Data(contentsOf: file) == kind.file)
    }

    @Test(arguments: FallbackKind.allCases)
    func bytesThatArentTheSignedOnesAreNeverKept(_ kind: FallbackKind) async throws {
        for wrong in [Data(repeating: 7, count: kind.file.count), kind.file.prefix(50), kind.file + Data([1])] {
            let rig = try FallbackRig(kind)
            defer { rig.cleanUp() }
            rig.network.set(Self.github, .file(wrong))
            rig.network.set(Self.site, .file(wrong))
            #expect(await rig.failure() != nil)
            #expect(!rig.hasTheSignedFile)
            #expect(rig.leftOnDisk.isEmpty)
            #expect(rig.network.downloads == [kind.listed, kind.onSite])
        }
    }

    @Test(arguments: FallbackKind.allCases, [false, true])
    func cancellingStopsAtOnceAndStartsNothingElse(_ kind: FallbackKind, _ alreadyOnTheSite: Bool) async throws {
        let rig = try FallbackRig(kind)
        defer { rig.cleanUp() }
        rig.network.set(Self.github, alreadyOnTheSite ? .refused : .startsThenSilence(kind.file.prefix(500)))
        rig.network.set(Self.site, .startsThenSilence(kind.file.prefix(500)))
        let running = Task { await rig.failure() }
        let last = alreadyOnTheSite ? Self.site : Self.github
        let deadline = Date().addingTimeInterval(20)
        while rig.network.asked(last).isEmpty, Date() < deadline { try await Task.sleep(nanoseconds: 20_000_000) }
        try await Task.sleep(nanoseconds: 200_000_000)
        let asked = rig.network.downloads, start = Date()
        running.cancel()
        #expect(await running.value == "Cancelled")
        #expect(Date().timeIntervalSince(start) < 3)
        try await Task.sleep(nanoseconds: 7_000_000_000)
        #expect(rig.network.downloads == asked)
        #expect(rig.leftOnDisk.isEmpty)
    }

    @Test(arguments: [
        "https://packs.example.com/MicroZ-LLC/AllInOneIME/releases/download/v9/a.tar.xz",
        "https://github.com/someone/AllInOneIME/releases/download/v9/a.tar.xz",
        "https://github.com/MicroZ-LLC/AllInOneIME-plugins/releases/download/v9/a.tar.xz",
        "https://github.com/MicroZ-LLC/AllInOneIME/archive/refs/tags/a.tar.xz",
    ]) func anyOtherAddressIsAskedOnceAndMayTakeItsTime(_ address: String) async throws {
        let host = try #require(URL(string: address)?.host)
        let failing = try FallbackRig(.languagePack, at: address)
        defer { failing.cleanUp() }
        failing.network.set(Self.site, .file(failing.kind.file))
        failing.network.set(host, .refused)
        #expect(await failing.failure() == "Can't reach \(host)")
        #expect(failing.network.asked(host).count == 1 && failing.network.asked(Self.site).isEmpty)

        let late = try FallbackRig(.languagePack, at: address)
        defer { late.cleanUp() }
        late.network.set(host, .late(late.kind.file, after: 9))
        try await late.get()
        #expect(late.hasTheSignedFile)
        #expect(late.network.asked(host).count == 1 && late.network.asked(Self.site).isEmpty)
    }

    @Test(arguments: FallbackKind.allCases, ["both refuse", "the site has no copy", "the site hangs", "both hang"])
    func whenEverythingFailsTheErrorNamesTheListedHost(_ kind: FallbackKind, _ fault: String) async throws {
        let rig = try FallbackRig(kind)
        defer { rig.cleanUp() }
        rig.network.set(Self.github, .refused)
        rig.network.set(Self.site, .refused)
        if fault == "the site has no copy" { rig.network.set(Self.site, .status(404)) }
        if fault.hasSuffix("hang") || fault.hasSuffix("hangs") { rig.network.set(Self.site, .silence, .refused) }
        if fault == "both hang" { rig.network.set(Self.github, .silence, .refused) }
        #expect(await rig.failure() == "Can't reach github.com")
        #expect(!rig.hasTheSignedFile && rig.leftOnDisk.isEmpty)
    }
}
